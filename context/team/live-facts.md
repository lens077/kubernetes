---
name: live-facts
layer: team
description: 目标 / 实现 / 观测归属与运行态现查纪律
---

# 运行态事实

## 三层归属

- **目标态**：`context/` 与根目录 `*-RUNBOOK.md` 描述契约与查法。
- **实现态**：源码与 `TODO.md` 的条目状态。
- **观测态**：现查命令的输出，不写进长期文档。

故障证据不能当稳态基线。一次探测的结果只用于当次判断，写进文档就会在下次变更时变成误导。

## 常见误判

- `gateway.apikv.com/` 404 是预期（Connect RPC 网关，探活 `/readyz`）。
- `crowdsec.apikv.com/health` 403 是 ipAllowList，不是 WAF 故障。
- 匿名 MinIO `AccessDenied` XML 是正常响应。

