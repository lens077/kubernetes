---
name: topology
layer: team
description: 节点 / siteId / 边缘入口 / 操作位置的唯一事实表
---

# 集群拓扑事实表

> 事实随集群变更，改这里要同步 `hosts/`。**不要从聊天记忆现编 siteId。**

## 节点角色

- `node7`（`106.55.46.23`，SSH 38413）：**边缘主入口（2026-12-12 从 node3 迁入）** ——
  pangolin 1.28.3 + gerbil + traefik 3.8.0 + crowdsec + SafeLine 六容器（tengine 以 profile 禁用）
  + apikv-site 静态站，共 11 容器（lyrapass-site 站点容器与路由已下线，2026-12-31
  移除其 Gatus 探针；恢复站点时连同 Pangolin 资源、DNS 与探针一起加回）。newt 二进制客户端已全部指向此处。
  ⚠️ 云防火墙（Lighthouse `lhins-os1jeiuh`）须放行 TCP 80/443、UDP 51820/21820、
  TCP 30001/30002/30004/30005、UDP 30003 —— 仅 ufw 放行不够，两层都要放（见 `NODE7-SECURITY-HARDENING-RUNBOOK.md`）。
- `node3`（`193.112.22.183`，SSH 34125）：**已退为纯业务后端** —— 入口栈（pangolin/gerbil/traefik/
  crowdsec/SafeLine/静态站，12 容器）2026-12-12 stop、**12-14 在 node7 演练验证完全迁移后已删除**；
  旧 `apikv-cert-renew` / `pangolin-strict-route` timer unit 也于 12-14 删除（备份在 node3
  `/root/node3-rollback-cleanup-backup-20261214/`）。仍跑 casdoor/postgres/
  ntfy/webhook/redis-gorse/licensed/blog + newt 客户端（站点 15 自环，已改连 node7）。
  casdoor（SSO IdP）12-14 修复：PG `server.crt` 过期致崩 4476 次，已同步 node7 证书（B6FC…FDA6/
  到期 2027-03-14，与边缘/casdoor 公网证书同一张）+ 纳入 node7 续期链自动分发；
  集群 Gatus `public-edge_casdoor` + `casdoor-pg-cert-expiry` 两探针外部监控健康与证书有效期。
- `node1`：已退役，0 容器，80/443 空闲，仅留 `crowdsec-firewall-bouncer`（指中心 LAPI）+ `fail2ban`。
  **node1 上的 `check_sites.py` 读的是割接冻结的旧 db，结论过期。**
- `k1/k2/k3`：机房 K8s 控制面与节点；组件安装须在 k1 的 `/root/kubernetes/`，
  `KUBECONFIG=/etc/kubernetes/admin.conf`，凭据 `/var/lib/k8s-installer/creds/`。
- `node2/node4/node5/node6`：主机级服务与数据源。

## siteId（Pangolin）

`node1-local=1(local)`、`node2=5`、`mac=6`、`k8s-cluster=11`、`k1=12`、`k2=13`、`k3=14`、
`node3=15`、`node4=16`、`node5=17`、`node6=18`、`Windows=19`（长期离线）、`node1=20`、`mac=21`、
`node7=22`（12-14 补装自连 newt；node7 同时是 Pangolin 服务端 + 主机级 newt 客户端，暂无 target 指向）。
面板 API（`components/newt/newt-host.sh list`）共 13 站点、当前 12 站点 online；仅 Windows(19) 离线、node1(20) 退役但客户端仍在线。
mac(21) 由 LaunchAgent `com.fosrl.newt`（`keepalive|runatload`）托管，切换后 12-12 13:33 已自愈重连
Pangolin 1.28.3、面板 online=True，重启可自动拉起。
⚠️ 站点 online 现在以 **node7** 服务端为准：`docker exec pangolin node -e '...读 /app/config/db/db.sqlite'`，
不再用 node3 的 `check_sites.py`（它读的是迁移时冻结的旧 db，结论过期）。

## 网络边界

- 云 ↔ 机房无 L3 通路；本地 Mac `~/.kube/config` 无 creds。
- 机房 k1/k2/k3 拉 GitHub 不通，用 `ghfast.top` 前缀；换镜像版本前逐节点 `crictl pull` 预拉。

## 主机级定时任务

- **node7（新入口）**：`apikv-cert-renew.timer`（12-12 迁入并启用，下次触发约 03:17+随机 45m）驱动
  `/usr/local/sbin/apikv-cert-renew` → acme.sh DNSPod DNS-01（`/home/acme.sh`）→ 指纹变化时
  `/usr/local/sbin/apikv-cert-distribute`（仅落盘 node7 的 `traefik/certs/apikv.com.crt|key` + 重启 traefik）。
  node7 无 blog 容器，distribute 已删除 blog 目标。状态在 `/var/lib/apikv-cert`（stage/deployed-fingerprint/
  notifications.json，host=node7），通知引擎 `/usr/local/lib/host-watchdog/{notify,certificate-notify}.py` +
  `/etc/host-watchdog/watchdog.env`（HOST_LABEL=node7）。备份见 node3 `/root/edge-migration-backup-20261212-115419/cert-chain/`。
  12-14 已用 `--force` 真实演练完整闭环：新证书到期 2027-03-14、ARI 下次续期 2027-03-01，
  指纹 B6FC…FDA6（acme=stage=traefik 实际三者一致），业务/WAF 回归通过。演练前备份 node7
  `/root/cert-force-drill-backup-20261214T024153Z` + 本机备份目录（.workbuddy/backup/cert-force-drill-pre-20261214）。
  ⚠️ fail-open 排查经验：若 WAF 突然全放行 + detector 报 `T1K invalid tag`，先比对插件源码 SHA256/镜像
  digest/PoolSize 排除迁移差异，再重启 traefik 重建 detector 连接即恢复（12-14 实测 200→403）。
- **node3（后端）**：`apikv-cert-renew.timer` 与 `pangolin-strict-route.timer` 均于 12-14 **删除 unit 文件**
  （此前已 stop+disable）；唯一续期执行点是 node7。仍跑 `otelcol`｜`host-watchdog.timer`｜
  `newt`（站点 15，已改连 node7）。node1 上对应 timer 全 stop + disable。

