# observability — 模块入口

vmalert 规则、OTel 改名、Gatus 探针与巡检归属

## 文档

| 文件 | 管什么 |
|---|---|
| [otel-metric-rename.md](experience/otel-metric-rename.md) | OTel 改写指标名导致值守查询选错指标 |
| [otlp-public-token-rotation.md](experience/otlp-public-token-rotation.md) | 集群 OTLP token 轮换后云主机 OTel 全量 401 与值班面板指标缺失 |
| [grafana-admin-credential-drift.md](experience/grafana-admin-credential-drift.md) | Grafana admin 本地降级凭据漂移与 13.4.1 四端真轮换 |
| [middleware-migration-alert-drift.md](experience/middleware-migration-alert-drift.md) | 组件迁移/删工作负载后告警配置漂移（Pod SD 抓取、absent 守卫、host-watchdog 清单、旧仓库副本 apply） |
