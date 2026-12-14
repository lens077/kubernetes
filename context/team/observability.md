---
name: observability
layer: team
description: 指标 / 日志 / 告警归属与门禁判据
---

# 可观测性契约

- 基线报告 `OBSERVABILITY-COVERAGE-BASELINE-2026-11-25.md` §7 是实施状态权威来源。
- 探针必须探「功能有没有推进」，不是探进程存活；缺数据不是零负载。
- OTel 会把 `dragonfly_uptime_in_seconds` 改名 `_total`，值守选用 `dragonfly_connected_clients`。
- `unless on ()` 必须包住整个 OR 守卫。
- 改 helm 模板要同步 10 份裸 deployment + prod overlay 的 JSON6902 下标。

## 门禁

`make host-metrics-check` 检查共享规则生成物与主机契约测试。

