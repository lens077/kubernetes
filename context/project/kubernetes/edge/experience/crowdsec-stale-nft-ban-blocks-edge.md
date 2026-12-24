---
name: crowdsec-stale-nft-ban-blocks-edge
layer: project/kubernetes/edge
module: edge
description: 客户端 crowdsec 残留 nft 元素封掉边缘 IP，表现为「TCP 握手不完成但抓包能看到 SYN-ACK」
---

# 客户端 crowdsec 残留 nft 元素封掉边缘 IP：抓包能看到 SYN-ACK，连接就是不成立

## 症状

多台主机同时无法访问边缘入口（node7 `106.55.46.23`），表现高度迷惑：

- `ping` 100% 丢包、`nc`/`curl` 到 443/38413/30001 全部超时；
- 但在**客户端**上 `tcpdump` 能看到：SYN 出去 → **SYN-ACK 正常回来**（校验和 `(correct)`）→ 客户端又重传 SYN，循环；
- 客户端内核没有回 RST，`conntrack -L` 里该流停在 `SYN_STATE SYN_RECV`；
- `iptables -L` 四个表（raw/mangle/nat/filter）**没有任何带计数的 DROP**；`ufw inactive`；`cilium-dbg monitor --type drop` 无事件；`dmesg` 无 martian；`nstat` 的 `TcpInErrs`/`TcpExtPAWSEstab` 不增长；
- 边缘侧反向（node7 → 客户端）同样不通，容易误判成「双向链路/运营商问题」；
- 同一台客户端到**其他**云主机（node4/5/6）完全正常，只有 node7 这一个 IP 不通。

2026-12-23 的实例：k1/k2/k3、node1/node2/node3 六台同时中招，4 个 newt 站点（node2/k1/k2/k3）离线，mtr 显示包在电信骨干 `14.18.199.106` 之后就不再有回程，一度被判断成「上游拦截」，实际与运营商无关。

## 关键陷阱

客户端主机上 crowdsec bouncer 用 **独立的 nft 表** `ip crowdsec` 落地封禁：

```
table ip crowdsec {
    chain crowdsec-chain-input {
        type filter hook input priority filter - 10; policy accept;
        ip saddr @crowdsec-blacklists-crowdsec counter ... drop
    }
}
```

- 这类表**不出现在 `iptables -L` 里**（不是 iptables-nft 的链），只查 iptables 会得到「没有拦截」的错误结论；
- `tcpdump` 抓包点在 AF_PACKET，**早于 netfilter**，所以包「看得见但内核拿不到」——这正是本症状的指纹；
- 该元素是**已过期决策的残留**：`cscli decisions list` 里已经没有这条决策（决策 4h 到期后被清），但 nft set 元素的 `timeout` 仍在走，继续 drop 到自己的超时为止。所以只看 `cscli` 也会误判成「没有封禁」。

## 判据

1. 在**客户端**抓包，确认 SYN-ACK 是否到达、校验和是否 correct：
   `tcpdump -nni <eth> -vvv "host <边缘IP> and tcp port 443" -c 6`
   —— 到了但连接不成 → 立刻跳到第 2 步，不要再查上游/运营商。
2. 查 nft 全量规则集，而不是 iptables：
   `nft list ruleset | grep -c "<边缘IP>"`（非 0 即命中）
3. 交叉验证：`cscli decisions list | grep <边缘IP>` 可能是 0（残留元素），此时**以 nft 为准**。
4. 顺手看 `nft list tables`，出现 `table ip crowdsec` / `table inet f2b-table` 就说明该机跑着 crowdsec/fail2ban 的 nft 落地。

## 处理

```bash
# 删单个残留元素（立即生效，不用重启 bouncer）
nft delete element ip crowdsec crowdsec-blacklists-crowdsec { <边缘IP> }
# IPv6 对偶表同理：ip6 crowdsec6 crowdsec6-blacklists-crowdsec
nc -z -w3 <边缘IP> 443 && echo OK
```

清理后 newt 会在 10–30s 内自动重连（`Server version: 1.28.3`），Pangolin 站点状态从 OFFLINE 转 online，不需要碰边缘。

## 防复发

- 边缘 IP 应当在这些客户端的 crowdsec/fail2ban 白名单里（源 IP 白名单放在 `/etc/crowdsec/parsers/s02-enrich/`，fail2ban 用 `ignoreip`），否则每次边缘被动探测/403 都可能再触发一次。node7 侧已有 `zz-self-ip-allowlist.yaml`；客户端侧则靠下面的 nft 硬保护，把「告警」和「断网」彻底分开。
- 别用「`/etc/hosts` 指到内网 IP」来绕过：本次 node3 的 `pangolin.apikv.com` 本来就被 VPC 私有 DNS 解析到 `10.1.8.14`，hosts 覆盖是冗余的配置漂移，真正修好公网路径后必须撤掉并 `diff` 校验回原样。
- **定时对账才是真正的护栏**（2026-12-24 补）：手工修一次不解决问题，残留元素会在下一次决策过期时重现。已落地
  `components/crowdsec-reconcile/`：六台主机（k1/k2/k3/node1/node2/node3）各跑 `crowdsec-reconcile.timer`（每 3h）
  + `reconcile.py`，把「nft set ↔ LAPI `decisions/stream`」的对账结论推成 8 条 OTLP gauge 进 VictoriaMetrics
  （`service_name="crowdsec-reconcile"`，resource 带 `host_name`），由 Gatus 的 4 条端点
  （`crowdsec-nft-reconcile` / `crowdsec-edge-not-blocked` / `crowdsec-autofix-review` / `crowdsec-reconcile-heartbeat`，
  组 `observability-pipeline`，6h）查 VM 判红并直推 ntfy。
- **硬保护根治 bouncer fail-static（2026-12-24 补）**：bouncer 拉不到 LAPI 时会保持旧规则（fail-static），
  光靠 3h 对账仍有最长 3h 的断网窗口。已把 6 台 bouncer 切成官方 `nftables.*.set-only: true`
  （只维护 set 内容），链与规则由 `components/crowdsec-reconcile/crowdsec-nft-rules.nft` 托管
  （`crowdsec-nft-rules.service` 开机先于 bouncer 执行），在 `crowdsec-chain-input` /
  `crowdsec-chain-forward` 的 drop 之前插入 `ip saddr 106.55.46.23 counter accept`。
  实测边缘 IP 注入封禁集后 `ok=0 blocked=1` 仍告警，但 TCP 443 到边缘**依然连通**；
  `crowdsec_reconcile_edge_allow_present` 为 1，`reconcile.py` 每次运行都会校验并在缺失时重建规则。
  三个 nft 坑：①独立高优先级 base chain 的 `accept` **挡不住**同 hook 后序链的 drop（必须写进执行 drop 的那条链）；
  ②managed 模式 bouncer 重启 flush 链、退出删整表，所以切换顺序必须是 `stop bouncer` → 等退出 → `nft -f` → `start bouncer`；
  ③set-only 只用单个 `crowdsec-blacklists` / `crowdsec6-blacklists`（不带 `-CAPI`/`-crowdsec` 后缀）。
- **自愈有闸门**：`--auto-fix` 只在「nft 里有边缘 IP 且 LAPI 里**没有**这条 ban」时才 `nft delete element`。
  LAPI 里那条决策还在时（`edge_ip_in_lapi=1`）删了 10s 内就会被 bouncer 加回来，必须先在 node7
  `docker exec crowdsec cscli decisions delete --ip 106.55.46.23`。这条约束写在脚本里，不要「顺手」把闸门去掉。
- 对账脚本实现上的五个坑（踩过、别改回去）：
  1. **`iptables -L` / `cscli decisions list` 都会得到「没有封禁」的错结论**，必须用
     `nft -j list table ip crowdsec`（以及 `ip6 crowdsec6`）解析集合元素；
  2. **LAPI 拉不到时不能把 nft 全量算成 stale**（会假红），要单独报 `lapi_reachable=0`；
  3. **stale 是有时间窗的**：LAPI 刚删决策、bouncer 还没在 `update_frequency`(10s) 周期里删元素，
     发现候选差异后必须隔 >10s（脚本 `SLEEP_BETWEEN=12`）复采一次，仍在才算残留；
  4. **stream 载荷约 2.1MB / 1.46 万条 ban**，平时 1s 返回但偶发超 45s，必须 gzip + 3 次重试
     （只超时一次就判「LAPI 挂了」会假红）；
  5. **`OnCalendar=*:0/3` 是每 3 *分钟***（`分:时`的分钟位步进），小时级要写 `*-*-* 0/3:00:00`——
     首版就写错、六台 3 分钟一轮跑了几分钟才被 `systemctl list-timers` 抓出来；改完用
     `systemd-analyze calendar` 校验 Normalized form 是 `00/3:00:00`。
- 对账还带来一个只能靠它发现的**因果闭合**：六台里任何一台把边缘 IP 写进 nft 之后，该机到 node7 的
  `decisions/stream` 也会被自己 drop 掉 —— 实测注入边缘 IP 后立刻 `lapi_reachable=0` + `blocked=1`。
  所以「LAPI 超时」联着「边缘被封」一起看，别当成两件事。
- 心跳是必须的：主机 timer 停了/脚本跑挂不会有 `ok` 指标更新，Gatus 的 `crowdsec-reconcile-heartbeat`
  查「10h 内 6 台都有 `run_timestamp_seconds`」才绿，否则永远绿＝没有告警。窗口取 5h/6h/10h 是因为
  timer 3h 一轮，要容纳一次漏跑 + 随机延迟（`RandomizedDelaySec=300`）。

## 证据

- [command] 客户端 `tcpdump -nni <eth> -vvv "host <边缘IP> and tcp port 443"`：SYN-ACK 到达且 `cksum (correct)`，客户端仍重传 SYN。
- [command] 客户端 `nft list ruleset | grep -c "<边缘IP>"` 返回非 0；`iptables -L` 四表无带计数 DROP，`ufw` inactive，`cilium-dbg monitor --type drop` 无事件。
- [command] `nft delete element ip crowdsec crowdsec-blacklists-crowdsec { <边缘IP> }` 后同一台机器 `nc -z -w3 <边缘IP> 443` 立即成功，newt 在 30s 内重连。
- [code] `/etc/crowdsec/` 与 `table ip crowdsec` 的 `crowdsec-chain-input`（`hook input priority filter - 10`，`ip saddr @crowdsec-blacklists-crowdsec ... drop`）。
- [command] 六台对账指标入库：`crowdsec_reconcile_ok{host_name=~"k1|k2|k3|node1|node2|node3"} == 1`（6 条，`lapi_bans=14545`，`blocked=0`，`stale=0`）。
- [command] 注入复现：k1 `nft add element ip crowdsec crowdsec-blacklists-crowdsec '{ 106.55.46.23 timeout 300s }'` 后
  `crowdsec-reconcile --no-push --json` 得 `ok=0 blocked=1 lapi_ok=0`（LAPI 同时被自己封掉）；`--auto-fix`
  走 service 路径得 `autofix=1 problems=[] ok=1`，`nft list set ... | grep -c 106.55.46.23` 归 0。
- [metric] Gatus 端点：`crowdsec-nft-reconcile` / `crowdsec-edge-not-blocked` / `crowdsec-autofix-review` /
  `crowdsec-reconcile-heartbeat` 首次探测全 `success=true`（`observability-pipeline` 组 41 条端点中 4 条为新增）。
- [command] 硬保护演练（12:48，k1 + node3）：`nft add element ip crowdsec crowdsec-blacklists '{ 106.55.46.23 timeout 300s }'` →
  `crowdsec-reconcile --no-push --json` 报 `ok=0 blocked=1 stale=1 allow=1`，但 `TCP 443` 到边缘仍 `OK`；
  注入 `203.0.113.254` → `stale=1`（对账未失效）；6 台 `set-only=2/2`、`allow=1`、`rc=0`，VM 中
  `crowdsec_reconcile_edge_allow_present` 6 条全 1。
- [code] `components/crowdsec-reconcile/{reconcile.py,install.sh,config.env,crowdsec-nft-rules.nft,crowdsec-nft-rules.service,crowdsec-reconcile.{service,timer},README.md}`；
  `components/gatus/endpoints.yaml` 的 4 条 `crowdsec-*` 端点。
- [command] 门禁：`bash scripts/verify-context.sh`（15/15）与 `bash harness/bin/harness canary` 全绿。

## 关联

- [crowdsec-bouncer-delete-side-effect.md](crowdsec-bouncer-delete-side-effect.md)：cscli 删 bouncer 会连带删同名活跃实例
- 边缘判障入口：[target-siteid-localhost.md](target-siteid-localhost.md)
