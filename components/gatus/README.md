# gatus —— 合成监控（黑盒探测 + 「数据真的到了吗」探针）

## 1. 定位

从集群内部周期性探测三类目标：公网入口（经 Pangolin/newt 的 `*.apikv.com`）、集群内各后端的健康端点，
以及**观测链路本身**。当前数据面探针只验证 Kubernetes 状态指标持续进入 VictoriaMetrics；
VictoriaLogs/VictoriaTraces 新鲜度仍是待补缺口；Alertmanager `Watchdog` 消失检测已纳入 endpoints。失败直推 ntfy，
不经过 Alertmanager，避免告警链路本身故障时无人通知。
配置沿用 node3 Pigsty 时代的 `/data/gatus/config.yaml`（2026-09-03 收割），探测目标改为集群内 Service。

## 2. 上游最佳实践

来源：[gatus 文档](https://github.com/TwiN/gatus)，v5.36.0

- 条件三件套：`[STATUS]`、`[CERTIFICATE_EXPIRATION] > 720h`、`[RESPONSE_TIME] < 5000`；JSON 体用 gjson 路径
  （`[BODY].status == success`、`len([BODY].data.result) > 0`）。
- 按周期设置 `failure-threshold` / `success-threshold`：1m 探针为 11/6，2m 为 6/4，5m 为 3/2，使首次失败至通知至少 10m、恢复至少 5m。
- custom provider 使用中文状态模板，故障 priority=4、恢复=2，`minimum-reminder-interval: 0s` 只发送状态转换。错误正文不拼进 JSON；端点名/组名必须为受控静态值。
- Gatus 保留绕过 bridge 的独立直推；指数重复由 bridge/host-watchdog 管理，Gatus 不循环提醒。
- `GATUS_CONFIG_PATH` 指向目录时合并目录下所有 YAML；`${VAR}` 从环境变量展开（凭据不进配置文件）。
- `metrics: true` 暴露 `gatus_results_*`，探测结果可进时序库。

## 3. 本集群取舍

| 上游默认/建议 | 本集群 | 原因 |
|---|---|---|
| 单文件配置 | `config.yaml`（全局）+ `endpoints.yaml`（端点） | 端点清单会频繁改，和全局配置分开 diff |
| 告警渠道必配 | ntfy 未配置时 install.sh 删掉 `alerting` 段和端点的 `alerts` 行 | 空 url 过不了 gatus 校验；先能看面板，凭据后补 |
| 探测公网只看 200 | 保留 node3 清单里的特例（`config-center-api` 401、`vault` 307） | 这些状态码就是「健康」的定义 |
| 只探进程存活 | 加 `observability-pipeline` 组，查 VictoriaMetrics 的集群状态指标新鲜度；2026-12-23 再增 4 条直查 VM 的 `pg-main-ca-*` 端点（到期/漂移/探针心跳/自动同步），由 Gatus 统一发 ntfy | Pod Ready 不等于数据正在流动，公网 TLS 证书探针也看不到集群内部 CA；CNPG CA 90 天自动轮换后消费方会静默持旧 CA 直到过期。阈值写进 PromQL，Gatus 只判 `len([BODY].data.result) > 0` |
| 只探本机/集群内 | 2026-12-24 增 4 条 `crowdsec-*` 端点（`crowdsec-nft-reconcile` / `crowdsec-edge-not-blocked` / `crowdsec-autofix-review` / `crowdsec-reconcile-heartbeat`），查六台客户端 CrowdSec 主机回传的对账指标（`service_name="crowdsec-reconcile"`） | 客户端的 `table ip crowdsec` 会残留过期决策的 nft 元素，2026-12-23 正是它封掉了边缘 IP `106.55.46.23`、六台全断。对账在主机侧（`components/crowdsec-reconcile/`），指标经 OTLP 回传，Gatus 只负责「红了叫人」；心跳端点查 10h 内 6 台都上报（timer 3h 一轮，容忍漏跑一次） |
| root 运行 | 非 root、只读根、`tmpfs /tmp`、内存 192Mi | 与 node3 的 compose 加固一致 |

## 4. 暴露方式

- 宿主网：`https://status.${CLUSTER_DOMAIN}`（状态页）
- 集群内：`http://gatus.ops.svc.cluster.local:8080`（`/metrics` 由 opentelemetry 组件抓取）

## 5. 验证

```bash
kubectl -n ops rollout status deploy/gatus
kubectl -n ops logs deploy/gatus | grep -iE 'error|invalid'                  # 配置错误在这里
curl -s https://status.${CLUSTER_DOMAIN}/api/v1/endpoints/statuses | jq '.[] | {group,name,ok:.results[-1].success}'
```

## 6. 踩坑

- `observability-pipeline` 组的查询语句写死了指标名/字段名（`k8s_deployment_available`、`system_cpu_time_seconds_total`、
  `kubernetes.pod_namespace`、`object.kind`）；名字随采集端配置变化会导致假红——红了先在 vmui 核对名字。
- 公网端点从集群内探测走的是节点出口；newt 是出站隧道，探到的是 Pangolin 的公网面，不是集群内路径。
- sqlite 在 PVC 上：`strategy: Recreate`，不要改成多副本。
- **PromQL `or vector(0)` 恒非空陷阱（2026-12-23 演练暴露）**：写「无异常记录」时不要用 `(max_over_time(...) or vector(0)) == 0`——`or` 两侧标签集不同会同时保留 `vector(0)`，使 `len(result) > 0` 恒真、探针永远绿；应使用 `absent(max_over_time(...))`。
- **VM 写入可见延迟**：探针 `/api/v1/import/prometheus` 返回 204 后，约 30–60 秒才在 `/api/v1/query` 可见；演练注入后别立刻判「指标没写进去」。VM 的 `delete_series` 只支持整条 series 删除，不支持按 `start/end` 时间范围删（400）。
