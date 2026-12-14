# node7 安全加固与 newt 隧道接入手册

> ⚠️ **2026-12-12 晚：node7 已升级为 Pangolin 边缘主入口**（从 node3 迁入），不再只是 newt 客户端宿主。
> 入口栈 = pangolin 1.28.3 + gerbil + traefik 3.8.0 + crowdsec + SafeLine 六容器 + 两静态站（12 容器），
> 全部 compose 部署在 `/home/docker/pangolin/`（主栈）与 `/data/safeline/`。
> DNS（`*.apikv.com` + `@`）已切 106.55.46.23；node3 入口容器 12-12 stop、**12-14 演练验证完全迁移后已删除**。
> **关键前置（踩过坑）**：云防火墙 Lighthouse `lhins-os1jeiuh` 必须放行 UDP 51820/21820 + TCP 30001/2/4/5 + UDP 30003，
> 仅 ufw 放行不够——缺 UDP 会让 newt WG 数据面全断、全站 502。
> 版本/拓扑真相源见 `context/team/upgrade-order.md` 与 `context/team/topology.md`；迁移复盘见当日 `.workbuddy/memory/`。
> **证书续期链条（12-12 已迁入 node7）**：`apikv-cert-renew.timer` 每日约 03:17+随机 45m 触发，
> acme.sh DNSPod DNS-01 续期 → 指纹变化时 `apikv-cert-distribute` 落盘 `traefik/certs/apikv.com.crt|key` 并重启 traefik；
> node7 无 blog 容器，distribute 已删 blog 目标。状态 `/var/lib/apikv-cert`，通知 host=node7。
> node3 同名 timer 已 12-14 删除 unit 文件。**12-14 已用 `--force` 真实演练完整闭环**：新证书到期 2027-03-14、
> ARI 下次续期 2027-03-01、指纹 B6FC…FDA6（acme=stage=traefik 三者一致），RENEW_EXIT=0，业务/WAF 回归通过；
> 演练前备份 node7 `/root/cert-force-drill-backup-20261214T024153Z`。原备份与 SHA256 在 node3
> `/root/edge-migration-backup-20261212-115419/cert-chain/`。
> **WAF fail-open 排查**：若 `.git/config` 从 403 变 200 + detector 报 `T1K invalid tag`，先比对插件源码 SHA256/
> 镜像 digest/PoolSize 排除迁移差异（12-14 实测均一致，非迁移引入），再重启 traefik 重建 detector 连接即恢复 403。

> 面向后续接手 node7 的 agent / 运维。记录 2026-12-12 完成的主机级安全加固现状、
> 关键路径与参数、newt 隧道接入前置条件，以及常见异常的处理方式。
> node7 = `106.55.46.23`，SSH alias `node7`，用户 `root`，端口 **38413**，密钥 `~/.ssh/id_ed25519`。
> OS：Ubuntu 26.04.1 LTS（代号 `resolute`，内核 7.0.0），主机名 `node7`。

---

## 1. 加固后现状（2026-12-12 生效并实测）

| 层面 | 状态 | 关键参数 / 路径 |
|---|---|---|
| SSH 端口 | 38413（22 已关闭，公网不可达） | 主配置 `/etc/ssh/sshd_config` 的 `Port 38413` |
| SSH 认证 | 仅公钥；密码与 keyboard-interactive 全禁 | `PasswordAuthentication no`、`KbdInteractiveAuthentication no`、`PermitRootLogin prohibit-password` |
| SSH 收紧 | 登录宽限 30s、重试 3 次、保活 300s×3、X11 关 | drop-in `/etc/ssh/sshd_config.d/99-hardening.conf` |
| 转发能力 | **保留开启**（TCP + agent forwarding） | `AllowTcpForwarding yes`、`AllowAgentForwarding yes` —— newt 隧道依赖出站，勿关 |
| fail2ban | v1.1.0，sshd jail 激活，nftables 封禁 | `/etc/fail2ban/jail.local`；bantime 1h / maxretry 3；journal match `_SYSTEMD_UNIT=ssh.service` |
| auditd | 4.1.2，6 条审计规则 | `/etc/audit/rules.d/node7-hardening.rules`（sshd_config / authorized_keys / fail2ban / ufw / sudoers） |
| 自动安全更新 | 启用，仅 security pocket | `/etc/apt/apt.conf.d/50unattended-upgrades`（已修正为 `${distro_id}:${distro_codename}-security`） |
| ufw | active，默认 deny in / allow out / deny routed | 放行 `38413/tcp` 与工作站出口 `171.105.164.29` |
| Docker | 29.10.2，已装（为 newt 准备） | iptables 有 DOCKER 链 + 云厂商 `YJ-FIREWALL-INPUT` 链 |

**备份位置**（回滚用）：
- SSH 配置整目录：`/root/node7-sshd-backup-20261212-105216/`（含 `sshd_config` 与 `sshd_config.d/`）
- 自动更新配置：`/root/50unattended-upgrades.bak-20261212-*`

### 已验证的判据（别只看"配了"）

```bash
# SSH 生效值（必须逐项对上）
ssh node7 '/usr/sbin/sshd -T | grep -iE "^(port|passwordauthentication|permitrootlogin|allowtcpforwarding|x11forwarding) "'
# fail2ban 能抓日志：fail2ban-regex 对失败样本 3/4 matched
# fail2ban 能封禁：fail2ban-client set sshd banip 203.0.113.77 → nft list ruleset 见 f2b-table → unbanip
```

---

## 2. newt 隧道接入（node7 同时是服务端 + 主机级 newt 客户端）

> **2026-12-14 补装完成**：此前迁移只 upgraded 了既有 9 套客户端、没有给 node7 本身建站点，
> 所以面板站点列表里一直缺 node7（服务端角色不等于 newt 客户端）。现已建站 `node7=siteId 22`，
> 安装主机级 newt 1.22.2 并自连本机公网入口 `https://pangolin.apikv.com`（本机 HTTPS 自连 200，hairpin 正常）。
> 当前无 target 指向 siteId 22，因此这次补装只补齐站点形态、不改变任何业务路由。

node7 用**主机级 newt**（systemd 服务），不是 k8s 里的 Deployment。在本机（有 SSH alias + 面板凭据）执行：

```bash
cd /Users/sumery/lens077/kubernetes/components/newt
NEWT_VERSION=1.22.2 ./newt-host.sh add node7   # 幂等：站点已存在则复用本机凭据，不会重建
./newt-host.sh list                            # 面板全站点 online 巡检
```

**前置条件 / 必须知道：**
- 面板管理员凭据放 `~/.pangolin-admin.env`（`PANGOLIN_ADMIN_EMAIL` / `PANGOLIN_ADMIN_PASSWORD`，不入库）。
- **secret 只在建站那一刻回显一次**，落在 node7 的 `/home/docker/newt/newt.env`（0600，已就位）。丢了只能面板删站重建。
- 版本线（2026-12-14 实测）：Pangolin 服务端 **1.28.3** / newt 客户端 **1.22.2**，两者独立版本线，升级顺序**先客户端后服务端**。`newt-host.sh` 默认 `NEWT_VERSION=1.22.2`（可用环境变量覆盖）。
- 云机拉 GitHub 不通，`newt-host.sh` 内置 `ghfast.top` 代理前缀。
- **ufw 默认 allow outgoing**，newt 是纯出站 WireGuard 客户端、不监听端口，所以不用为隧道额外放行入站；但也**不要**为"方便"去关 ufw 或开 22。
- 端点占用不冲突：gerbil 的 docker-proxy 监听 UDP 51820/21820，newt 是出站客户端用临时源端口。
- 验证判据（缺一不可）：
  ```bash
  ssh node7 'journalctl -u newt.service -n 30 --no-pager'   # 期望 Newt version 1.22.2 / Server version: 1.28.3 / Tunnel connection established
  ./newt-host.sh list                                       # node7 siteId=22 online=True
  ```
  **别把 `systemctl is-active newt` 当隧道通了** —— 参数错时进程会打印 usage 后退出再被拉起，看着"active"。
  面板 `online` 由心跳刷新，握手成功后可能滞后数秒；`newt-host.sh` 现会重试等待 30s 再判失败。
- 建站前备份：node7 `/home/docker/pangolin/config/db/backups/db_before-self-newt-20261214T050212Z.sqlite`
  （`sqlite3.backup()` 一致性快照）+ `/root/self-newt-sites-before-20261214T050212Z.txt`（原 12 站点清单）。

---

## 3. 常见情况处理（症状 → 动作）

### 3.1 SSH 连不上 node7（最高优先级：先排除自封）

1. 从本机测端口：`nc -z -w 4 106.55.46.23 38413`（通则走第 2 步，不通看第 4 步）。
2. 用密钥显式连：`ssh -p 38413 -i ~/.ssh/id_ed25519 root@106.55.46.23`。若报 `Permission denied (publickey)`，多半是 authorized_keys 被改，走审计查（见 3.4）。
3. 若刚改过 sshd 配置：**用备份回滚**——
   ```bash
   ssh node7 'cp -a /root/node7-sshd-backup-20261212-105216/sshd_config /etc/ssh/sshd_config && \
              cp -a /root/node7-sshd-backup-20261212-105216/sshd_config.d/. /etc/ssh/sshd_config.d/ && \
              /usr/sbin/sshd -t && systemctl reload sshd'
   ```
   改 sshd 必须遵循：备份 → `sshd -t` 校验 → `reload`（**不要 restart**，会断当前会话）→ 新开连接验证。
4. 若怀疑 ufw 锁死：本机无法 SSH 时，等 5 分钟（当初启用时挂过自动回滚 timer，已验证成功后取消）；或经云厂商 VNC/救援进机器 `ufw disable`。**不要**在没确认出口 IP 已被 ignore 的情况下 `fail2ban-client banip` 自己的 IP。

### 3.2 fail2ban 把合法 IP 封了

工作站出口 IP `171.105.164.29`、内网 `10/8`、`172.16/12`、`192.168/16` 已在 `ignoreip`。若仍被封：
```bash
ssh node7 'fail2ban-client status sshd'                       # 看 Banned IP list
ssh node7 'fail2ban-client set sshd unbanip <IP>'             # 解封
ssh node7 'grep -i "Ban " /var/log/fail2ban.log | tail'       # 确认来源与规则
```
新增需忽略的 IP：编辑 `jail.local` 的 `ignoreip`（逗号/空格分隔），`systemctl restart fail2ban`。

### 3.3 newt 隧道不通 / 面板 offline

按序排查：
1. 进程与日志：`ssh node7 'journalctl -u newt.service -n 50 --no-pager'`。
   - `Tunnel connection established` + `Server version: 1.28.3` → 正常。
   - 反复 `Connection to server lost` → 查 node7 到 `pangolin.apikv.com:443` 的连通（`ssh node7 'curl -sv telnet://pangolin.apikv.com:443'`），参考 node4 的同类遗留问题。
   - `flag provided but not defined: -endpoint` → 版本拉错（拉成 1.5.x），核对二进制版本。
2. 凭据：`ssh node7 'cat /home/docker/newt/newt.env'`（含 secret，**别贴到对话/仓库**）；缺失或错 → 面板删站重建。
3. 面板：`./newt-host.sh list` 看 `online`；同一凭据两个进程会互相顶替，确认只有一个 newt 在跑。
4. 版本配平：`Newt version 1.22.2` 与 `Server version 1.28.3` 都要对；服务端升级会断隧道几秒后自愈，**此时不要手动 restart 客户端**。

### 3.4 审计 / 可疑登录排查

```bash
ssh node7 'ausearch -k ssh_authkeys | tail -20'     # authorized_keys 变更
ssh node7 'ausearch -k cfg_sshd | tail -20'         # sshd 配置变更
ssh node7 'grep -iE "Failed|Invalid user|Accepted" /var/log/auth.log | tail -30'
```
fail2ban 日志：`/var/log/fail2ban.log`。审计规则来自 `/etc/audit/rules.d/node7-hardening.rules`，改后 `augenrules --load && systemctl restart auditd`。

### 3.5 自动更新异常

```bash
ssh node7 'unattended-upgrades --dry-run --debug 2>&1 | grep -iE "Allowed origins|No packages|upgraded"'
```
若日志出现某 pocket 被 `Marking not allowed ... -32768`，说明源不匹配；当前已限定 `resolute-security`，不要再改回裸 `${distro_codename}`（那样反而漏掉安全更新）。

---

## 4. 边界与禁忌（踩过的坑）

- **不要关 `AllowTcpForwarding` / `AllowAgentForwarding`**：当初为 SSH 收紧特意保留，newt 及后续隧道依赖出站能力。
- **不要开回 22 端口、不要启用密码登录**：这是本轮加固的核心成果。
- **改 sshd 用 reload 不用 restart**；任何 sshd/ufw 变更前先确认当前出口 IP 在白名单/ignore 中，并保留回滚路径。
- **Docker 与 ufw**：ufw 默认 `deny (routed)`，会影响 Docker 容器间转发；但主机级 newt 是 systemd 进程、不走 Docker 网桥，暂不受影响。若以后在 node7 跑容器且网络异常，再单独处理 `FORWARD`/`DOCKER-USER` 链，别为此关 ufw。
- **凭据不入库**：面板管理员凭据在 `~/.pangolin-admin.env`，newt secret 在 node7 本机 `newt.env`，都不提交到本仓。
- 主机名解析：`target` 若写 `127.0.0.1` 指"该 site 的 localhost"（newt 站点视角），不是边缘主机；暴露服务时的 target 口径见 `components/newt/README.md`。

## 5. 后续接入待办（非本轮范围）

- 若要把 node7 纳入主机巡检：`components/host-watchdog/hosts/` 加 `node7.env`，按 `install.sh`（默认 dry-run，`CONFIRM=yes` 才写）→ `verify.sh` 流程；注意 `PANGOLIN_IGNORE_SITES` 按精确名称忽略。
- 若要把 node7 纳入可观测性：`hosts/observability/hosts.json` 加该机后 `make host-metrics-generate && make host-otel CONFIRM=yes H=node7`。
- newt 站点建好后，更新 `context/team/topology.md` 的站点/siteId 表（当前 node1–node6 已登记，node7 待补）。
