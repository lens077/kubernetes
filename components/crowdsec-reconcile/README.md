# crowdsec-reconcile —— CrowdSec 客户端 nft 落地与中央 LAPI 的对账

## 1. 定位

六台装过 `crowdsec-firewall-bouncer` 的主机（k1、k2、k3、node1、node2、node3）把中央 LAPI
（node7 容器 `crowdsec`）下发的 ban 落进**自己的** nft 表 `table ip crowdsec`。
2026-12-23 出过这样的事故：决策在 LAPI 侧过期被删了，nft set 里的元素还留着自己的
`timeout` 继续 drop，其中一条正是边缘入口 IP `106.55.46.23` —— 六台主机全都连不上边缘，
4 个 newt 站点离线，表现是「tcpdump 能看到 SYN-ACK 但连接不成立」。

本组件做两层防御：

1. **硬保护（根治 fail-static）**：把 bouncer 改成官方支持的 `nftables.*.set-only: true`，
   只让它维护 set 内容；`table ip crowdsec` / `ip6 crowdsec6` 的链和规则由本组件托管
   （`crowdsec-nft-rules.nft` + `crowdsec-nft-rules.service`），在 drop 规则**之前**插入
   `ip saddr 106.55.46.23 counter accept`。即使 bouncer 拉不到 LAPI、fail-static 长期保留
   含边缘 IP 的旧规则，边缘 IP 也不会被 drop（对账仍会报 `blocked=1` 叫人处理）。
2. **定时对账**：主机侧 systemd timer（`crowdsec-reconcile.timer`，`OnCalendar=*-*-* 0/3:00:00`，
   每 3 小时）跑 `reconcile.py`，推 8 条 OTLP gauge 指标进 VictoriaMetrics；
   `components/gatus/endpoints.yaml` 的 `crowdsec-nft-reconcile` 等 4 条端点查这些指标，红了直推 ntfy；
   命中边缘 IP 且 LAPI 里**没有**这条 ban 时自动 `nft delete element`（自愈），
   否则只告警（删了 bouncer 10s 内会加回来，得先删 LAPI 决策）。

凭据真相源是集群 Secret `opentelemetry/otlp-public-auth`（与云主机 otelcol 同一把），
落在主机 `/etc/crowdsec-reconcile/otlp.token`（0600），不入仓库、脚本不打印。

## 2. 上游最佳实践

- `crowdsec-firewall-bouncer`（nftables 模式）用 `nftables.ipv4.table` / `.ipv6.table`
  指定的独立表落地封禁，元素带 `timeout`/`expires`；
- 决策的真相源是 LAPI `GET /v1/decisions/stream?startup=true`（`X-Api-Key` 用 bouncer 自己的
  key，只读），返回 `{"new": [...], "deleted": [...]}`，每条含 `scope`/`type`/`value`/`origin`；
- bouncer 按 `update_frequency`（本集群设 10s）增量同步，正常路径下 nft 与 LAPI 应在 10s 内收敛。

## 3. 本集群取舍

| 上游/直觉做法 | 本集群 | 原因 |
|---|---|---|
| bouncer 默认 managed 模式 | **`set-only: true` + 托管链/规则** | bouncer fail-static 会在 LAPI 不可达时保留旧规则；managed 模式重启 flush 链、退出删整表，自定义 accept 规则活不下来。set-only 是官方文档支持的「只管 set 内容」模式 |
| 独立高优先级 base chain 里 `accept` | **把 `accept` 写进 bouncer 自己的链、位于 drop 之前** | 实测 nftables 同 hook 的多个 base chain 都会执行，先跑的 `filter - 11` 里 `accept` 挡不住后序 `filter - 10` 的 `drop` |
| 集群 CronJob 去查各主机 | **主机侧 systemd timer** | Pod 看不到别的主机的 netfilter；6 台里 k1/k2/k3/node1 没有主机级 otelcol，要跑 CronJob 得给集群配 6 套 SSH 私钥。判据放主机侧、结论用 OTLP 推回来，比 SSH 反向登录脆性低得多 |
| 只查 `cscli decisions list` | **查 nft set + 对 LAPI stream** | 残留元素恰恰是「cscli 里已经没有」的那种；只看 cscli 会得到「没有封禁」的错结论 |
| 只查 `iptables -L` | **`nft -j list table ip/ip6 crowdsec`** | crowdsec 用独立 nft 表，不出现在 iptables 里 |
| LAPI 拉不到就把差异全算 stale | **单列 `lapi_reachable` 指标** | 拉取失败时 nft 全量都会被算成「残留」，会假红；LAPI 不可达本身是另一件事 |
| 发现差异就删（立刻自愈） | **等一个 bouncer 周期复查**（`SLEEP_BETWEEN=12`） | LAPI 刚删决策、bouncer 还没同步的 10s 时间窗里，差值不是残留 |
| 无条件删边缘元素 | **`--auto-fix` 有闸门**：只有 LAPI 里没有这条 ban 才删 | LAPI 里真有这条 ban 时，删了 10s 内会被 bouncer 加回来；那种要先去 node7 `cscli decisions delete` |
| 每次直接拉 stream | **gzip + 3 次重试**（45s 超时） | 实测 stream 约 2.1MB / 1.46 万条 ban，平时 1s 返回但偶发超 45s；一次超时就判「LAPI 挂了」会假红 |
| 无心跳假设 | 额外推 `crowdsec_reconcile_run_timestamp_seconds` | 探针自己挂了（timer 停了/Pod 崩了）不会有任何告警；Gatus 查「8h 内不足 6 台上报」即红（查询窗口取 10h，见 `components/gatus/endpoints.yaml`） |

指标（OTLP gauge，resource 带 `host.name` → VM 里是 `host_name`，`service.name=crowdsec-reconcile`）：

| 指标 | 含义 |
|---|---|
| `crowdsec_reconcile_ok` | 1=通过 0=有问题（LAPI 不可达 / 有边缘元素 / 有残留 / 表缺失 / 白名单不在位 / bouncer 非 active） |
| `crowdsec_reconcile_stale_elements` | nft 有、LAPI 活跃 ban 里没有的元素数（残留） |
| `crowdsec_reconcile_blocked_edge_elements` | nft 里命中 `EDGE_IP`（106.55.46.23）的元素数，**必须 0** |
| `crowdsec_reconcile_edge_ip_in_lapi` | 中央 LAPI 是否又把边缘 IP 判成 ban（1=有，需人工删决策） |
| `crowdsec_reconcile_lapi_reachable` | 能否取到 `/v1/decisions/stream`（0/1） |
| `crowdsec_reconcile_edge_allow_present` | 边缘 IP 白名单规则是否在 input/forward 两条链都位于 drop 之前（0/1；缺失时 `reconcile.py` 会先自动重建托管规则） |
| `crowdsec_reconcile_autofix_elements` | 本次运行自动删除的元素数（单次值，不是计数器；不要用 `increase()`） |
| `crowdsec_reconcile_run_timestamp_seconds` | 心跳（死人开关；Gatus 判 8h 内 6 台都上报） |

## 4. 部署

```bash
# 1) 先看要做什么（只读，默认行为）
bash components/crowdsec-reconcile/install.sh

# 2) 实际下发到 6 台（覆盖脚本/配置/单元，写 token，enable+start timer，并立刻跑一次验证）
CONFIRM=yes bash components/crowdsec-reconcile/install.sh

# 3) 只读查现状
bash components/crowdsec-reconcile/install.sh --verify k1 node3
```

下发是幂等的：覆盖 `/usr/local/sbin/crowdsec-reconcile`、`/etc/crowdsec-reconcile/config`、
`/etc/crowdsec-reconcile/otlp.token`、`crowdsec-nft-rules.nft` 和三个 systemd 单元，然后 `daemon-reload`。
**只在首次把 bouncer 切到 `set-only` 时重启一次 bouncer**（原配置备份为
`crowdsec-firewall-bouncer.yaml.bak-before-set-only-20261224`）；之后重复执行不重启任何服务。
切回 managed：还原备份、停用 `crowdsec-nft-rules.service`、删掉托管表后重启 bouncer。

## 5. 验证

```bash
# 主机上单跑（不推送）
ssh k1 'crowdsec-reconcile --config /etc/crowdsec-reconcile/config --no-push --json'

# 指标进 VM 了吗（注意 VM 写入有 30–60s 可见延迟）
kubectl get --raw '/api/v1/namespaces/victoriametrics/services/vm-single-victoria-metrics-single-server:8428/proxy/api/v1/query?query=crowdsec_reconcile_ok' | head -c 500
kubectl get --raw '/api/v1/namespaces/victoriametrics/services/vm-single-victoria-metrics-single-server:8428/proxy/api/v1/query?query=crowdsec_reconcile_run_timestamp_seconds' | head -c 500

# Gatus 端点（部署后）
kubectl -n ops logs deploy/gatus | tail -20
```

**注入验证（已做）**：在 k1 / node3 上
`nft add element ip crowdsec crowdsec-blacklists '{ 106.55.46.23 timeout 300s }'`
→ 脚本 `--no-push --json` 报 `ok=0 blocked=1 stale=1 allow=1`，但 `TCP 443` 到边缘**仍连通**（硬保护生效）；
`--auto-fix` 后 `nft list set` 里该元素消失、`blocked` 回 0、`autofix=1`。
stale 验证：注入 `203.0.113.254` → `stale=1`。白名单缺失演练：删掉 `crowdsec-chain-input` 的 accept 规则后
跑一次 `reconcile.py`，会自动 `nft -f` 重建托管规则并恢复 `allow=1`。

## 6. 踩坑

- **nft 表 ≠ iptables 链**：`iptables -L` 四个表不会有带计数的 DROP，必须 `nft list ruleset` / `nft -j list table ip crowdsec`。
- **`tcpdump` 早于 netfilter**：抓包能看到 SYN-ACK 但连接不成立 —— 这个指纹直接指向本机 netfilter 丢包，别再查上游。
- **LAPI 里那条决策还在**：`edge_ip_in_lapi=1` 时**先**在 node7 删决策（`docker exec crowdsec cscli decisions delete --ip 106.55.46.23`），再在本机删 nft 元素；反过来删了也会被 bouncer 加回来。
- **node7 自身也会被封**：2026-12-23 的 `decision 14816012` 用 `http-generic-403-bf` 封了自身公网 IP（hairpin 流量以自身 IP 为源拿 403 触发）。已在 node7 加白名单 `config/crowdsec/etc/parsers/s02-enrich/zz-self-ip-allowlist.yaml`（`filter: evt.Meta.source_ip == "106.55.46.23"`）；客户端侧则在 nft drop 前加 `ip saddr 106.55.46.23 accept` 硬保护，两层隔离「告警」与「断网」。
- **同 hook 不同 base chain 的 `accept` 不短路**：建 `filter - 11` 的独立链写 `accept`，`filter - 10` 里 bouncer 的 `drop` 照样生效（2026-12-24 实测）。必须把 accept 规则插到执行 drop 的那条链里、排在 drop 前面。
- **managed 模式 bouncer 重启会 flush 链、退出会删整表**：往 bouncer 自有链插的规则活不过一次重启；直接从 managed 切 `set-only` 会因退出删表导致 `could not find table 'crowdsec'`。正确顺序：`systemctl stop bouncer` → 等它完全退出 → `nft -f crowdsec-nft-rules.nft` → `systemctl start bouncer`。
- **`set-only` 用的 set 名不带 origin 后缀**：managed 模式是 `crowdsec-blacklists-CAPI` / `-crowdsec`，set-only 模式按配置 `blacklists_ipv4` 用单个 `crowdsec-blacklists`（ip6 同理）。规则里引用错名字，set 有元素也不会被 drop。
- **OTLP token 是轮换过的共享凭据**：11-25 轮换后云主机 otelcol 持旧 token 断了 28 天（见 `observability/experience/otlp-public-token-rotation.md`）。本组件下发时从集群 Secret 现取，轮换后重跑 `CONFIRM=yes install.sh` 即可同步。
- **VM 写入有 30–60s 可见延迟**：别用「刚推完就查不到」判「没写进去」。
- **`OnCalendar=*:0/3` 是每 3 *分钟*，不是每 3 小时**：`systemd-analyze calendar '*:0/3'` 归一化成 `*-*-*-* *:00/3:00`（每小时的第 0/3/6… 分钟）。2026-12-24 首版就写成这样，6 台每 3 分钟拉一次 2.1MB 的 LAPI stream。小时级步进必须 `*-*-* 0/3:00:00`（归一化 `00/3:00:00`），装完用 `systemctl show crowdsec-reconcile.timer -p TimersCalendar` 核对 `next_elapse`。
- **3 小时一轮的指标必须用 `last_over_time(...[5h])`**：6 台写入时刻本就错开，瞬时查询的 5min lookback 里只会有 5 条（实测 `count()` 得 5 而非 6）。心跳同理用 `[10h]` 窗口 + `time() - last_over_time(...) < 28800`。
- **`or vector(0)` 恒非空**：Gatus 侧写条件要用 `absent(...)`，不能用 `(x or vector(0)) == 0`（见 `components/gatus/README.md` §6）。
