# 计划：CrowdSec 残留 nft 封禁对账（Gatus 定时对账 + 经验沉淀）

> **Status**: `done`
> **Updated**: 2026-12-24

## 目标

1. 在 6 台装有 `crowdsec-firewall-bouncer` 的主机（k1、k2、k3、node1、node2、node3）定时对账：
   `table ip crowdsec` / `ip6 crowdsec6` 的 nft 元素 ↔ 中央 LAPI `GET /v1/decisions/stream` 的活跃 ban，
   检测残留元素、边缘 IP（node7 `106.55.46.23`）是否被封、bouncer 是否 active。
2. 把对账结论以 OTLP gauge 指标推入 VictoriaMetrics，由 Gatus 新增端点定时查 VM 判断，异常时直推 ntfy。
3. 把「为什么会出现、判据、修复、防复发」写成经验文档并登记索引。

## 方案取舍

- **部署在主机侧（systemd timer），不是集群 CronJob**：Pod 看不到别的主机的 netfilter；6 台里多数
  （k1/k2/k3/node1）没有主机级 otelcol，CronJob 还要给集群配 6 套 SSH 私钥。
  主机侧判断、OTLP 推回集群、Gatus 查 VM。
- 组件：`components/crowdsec-reconcile/{reconcile.py,install.sh,config.env,crowdsec-nft-rules.nft,crowdsec-nft-rules.service,crowdsec-reconcile.{service,timer},README.md}`。
- **硬保护（12:40 后补，根治 bouncer fail-static）**：6 台 bouncer 改 `nftables.*.set-only: true`（只维护 set 内容），
  链与规则由 `crowdsec-nft-rules.nft` / `crowdsec-nft-rules.service` 托管，在 `crowdsec-chain-input` /
  `crowdsec-chain-forward` 的 drop 之前插入 `ip saddr 106.55.46.23 counter accept`。
  这样即使 bouncer fail-static 长期保留含边缘 IP 的旧规则，边缘也不会断网；对账仍报 `blocked=1` 叫人处理。
- 调度：`OnCalendar=*-*-* 0/3:00:00` + `RandomizedDelaySec=300` + `Persistent=true`，每 3 小时。
- 指标（`service_name="crowdsec-reconcile"`，resource 带 `host.name` → VM 里 `host_name`）：
  `crowdsec_reconcile_ok`、`_stale_elements`、`_blocked_edge_elements`、`_edge_ip_in_lapi`、
  `_lapi_reachable`、`_edge_allow_present`、`_autofix_elements`、`_run_timestamp_seconds`。
- 自愈闸门：`--auto-fix` 仅在 `blocked>0` 且 `edge_ip_in_lapi==0` 时 `nft delete element`；
  LAPI 里仍有该 ban 时先在 node7 `cscli decisions delete --ip 106.55.46.23`。
- Gatus 4 条端点（`observability-pipeline` 组，6h，failure 1 / success 1）：
  `crowdsec-nft-reconcile`（min ok==1 且 count>=6）、`crowdsec-edge-not-blocked`（absent blocked>0 或 edge_in_lapi>0）、
  `crowdsec-autofix-review`（absent max_over_time autofix>0）、`crowdsec-reconcile-heartbeat`（10h 内 6 台有上报）。
  用 `absent(...)` 语义而非 `(x or vector(0))==0`（后者恒非空，2026-12-23 演练教训）。

## 验收标准

- 6 台主机对账组件已安装、timer enabled/active、单次运行 rc=0 与指标入库。见下方完成自检第 1、2 条。
- 注入边缘 IP 能判红（`ok=0 blocked=1`），`--auto-fix` 自愈后 `autofix=1 blocked=0`。见第 3、4 条。
- 注入非边缘测试 IP 只报 `stale=1` 不误删。见第 3 条。
- Gatus 4 条端点上线、首次探测全 success，异常时查询为空。见第 5 条。
- 经验文档「防复发/证据」已补，索引已登记，门禁与 canary 全绿。见第 6、7 条。

## 踩坑（已写进经验文档与 README）

1. `OnCalendar=*:0/3` 是**每 3 分钟**，不是每 3 小时；小时级必须 `*-*-* 0/3:00:00`。
2. `autofix` 指标原名 `_total` 但它是单次值，被改成 `_autofix_elements`（避免被 `increase()` 误用）。
3. 自愈后重采不允许强置 `ok=1`；`problems` 要清空重算，否则出现 `ok=1` 与「LAPI stream 失败」并存。
4. 注入边缘 IP 会把本机到 node7 的 `decisions/stream` 一并封掉 → `lapi_reachable=0`，两件事一起看。
5. `nft` 表独立于 iptables、`cscli decisions list` 看不到残留；LAPI 拉不到不能把 nft 全量算 stale；
   stale 复查要等 > bouncer 的 `update_frequency`(10s)；stream 2.1MB 需 gzip+重试。
6. 边缘 IP 硬保护五个坑：①同 hook 不同 base chain 的 `accept` 不短路后序链 drop，必须写进执行 drop 的那条链；
   ②managed 模式 bouncer 重启 flush 链、退出删整表，切换必须 `stop bouncer` → 等退出 → `nft -f` → `start bouncer`；
   ③set-only 用单个 `crowdsec-blacklists`（不带 `-CAPI`/`-crowdsec` 后缀）；
   ④托管规则必须自己声明 named counter，否则 `counter name "processed"` 报 `No such file or directory`；
   ⑤`install.sh` 的远端 heredoc 未加引号，新增远端变量必须 `\$` 转义，否则本地 `set -u` 报 unbound variable。

## 完成自检

- 6 台 timer 均为 `*-*-* 00/3:00:00`（每 3h）且 enabled/active —— 证据：6 台 `systemctl show crowdsec-reconcile.timer -p TimersCalendar` 一致，`systemctl list-timers` next 均在 06:00 前后
- 6 台对账指标入库且 `ok=1` —— 证据：VM `crowdsec_reconcile_ok` 6 条（k1/k2/k3/node1/node2/node3 全 1，`lapi_bans=14545`、`blocked=0`、`stale=0`）
- 失败路径真的会红 —— 证据：k1 注入 `106.55.46.23` 后 `ok=0 blocked=1 lapi_ok=0`；注入 `203.0.113.254` 后 `ok=0 stale=1`，Gatus 同款 PromQL `min(last_over_time(...ok[5h]))==1` 返回空
- 自愈路径干净 —— 证据：注入边缘 IP 后 service 日志 `autofix=1 ok=1 problems=[]`，`nft list set ... | grep -c 106.55.46.23` 为 0；测试残留 `autofix_elements` series 已从 VM 删除
- Gatus 端点上线并全绿 —— 证据：`kubectl -n ops rollout status deploy/gatus` 成功；`/api/v1/endpoints/statuses` 41 条中 4 条 `crowdsec-*` 均 `success=true`，无 failing 端点
- 经验文档与索引 —— 证据：`context/project/kubernetes/edge/experience/crowdsec-stale-nft-ban-blocks-edge.md` 的「防复发」补 5 类坑与组件说明、「证据」补 command/metric 条目；`edge/INDEX.md` 已收录该文档
- 边缘 IP 硬保护生效 —— 证据：6 台 `bouncer=active set-only=2/2 nft-rules=active allow=1 rc=0`；k1/node3 注入 `106.55.46.23` 到 `crowdsec-blacklists` 后 `ok=0 blocked=1 allow=1` 但 TCP 443 到边缘仍 OK；VM `crowdsec_reconcile_edge_allow_present` 6 条全 1
- 门禁与 canary —— 证据：`bash scripts/verify-context.sh` 15/15；`bash harness/bin/harness canary` 21 探针全过，其中新增 `check_selfcheck_item_forms` 回归（普通列表条目带证据放行、缺 `—— 证据` 仍红）

## 顺带修掉的门禁互斥

本任务写 `done` 计划时撞上一条规则冲突：决策 `context/decisions/proposed/2026-12-08-tasks-status-over-checkbox.md`
禁止 `tasks/` 出现复选框（`PROGRESS-SRC` 会拦），但 kit 的 `SELFCHECK` 只认 `- [x]` 条目 ——
标 `done` 的计划怎么写都违规（上一份 `host-metrics-unification.md` 是靠把 7 个复选框塞进
`baselines/progress.baseline.txt` 绕开的）。按决策意图改的是检查而不是基线：
`harness/checks/85-selfcheck.sh` 的条目匹配接受普通 `- ` 条目，同时补 canary 回归与正样本修正
（原正样本写 `Status: done`，命不中本仓正则、恒绿没测到判定）。触发事故写在检查注释与
`harness/docs/adaptation-k8s.md`「本仓对 kit 检查判定的改动」。

## 关联文档

- 经验：`context/project/kubernetes/edge/experience/crowdsec-stale-nft-ban-blocks-edge.md`
- 组件：`components/crowdsec-reconcile/README.md`、`components/gatus/endpoints.yaml`、`components/gatus/README.md`
- 参考：`components/gatus/README.md` §6（`or vector(0)` 陷阱）、`context/project/kubernetes/observability/experience/otlp-public-token-rotation.md`
