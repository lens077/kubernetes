---
name: runbook
layer: team
description: 提交前必跑的验收锚点、按改动类型的必读路由与门禁入口
---

# 提交前 runbook

## 0.1 按改动类型的必读路由

| 改动 | 必读 | 必跑 |
|---|---|---|
| 组件清单 / `component.env` | `component-contract.md` | `make contracts` |
| 边缘 / Pangolin / newt / 隧道 | `topology.md`、`context/project/kubernetes/edge/INDEX.md` | `make pangolin-check` |
| 凭据 / Secret / ESO | `credentials.md` | `bash scripts/verify-context.sh` |
| 升级 / 版本线 | `upgrade-order.md` | 逐节点 `crictl pull` 预拉 |
| 可观测性规则 | `observability.md` | `make host-metrics-check` |
| 长期计划 / 决策 | `context/harness-framework/knowledge-layering.md` | `bash scripts/verify-context.sh` |
| harness 门禁本身 | `context/decisions/implemented/2026-12-08-harness-adaptation.md` | `harness/bin/harness canary` |

## 1. 通用锚点

```bash
bash scripts/verify-context.sh            # 文档结构与文档责任（必跑）
bash scripts/verify-context.sh fast       # 快检（pre-commit）
bash harness/bin/harness doctor           # 配置/依赖/lock 自检
```

放行以「命令真绿」为准，不以模型自报为准。没有对应验证器的改动，在交付里如实写「未验证」。

## 2. 集群改动的验收

- 安装器阶段：`make cluster-plan` 预览 → 用户授权 → `make cluster-install`。
- 组件：`make component-install COMPONENT=<name>`，不默认全量重装。
- 网关/隧道：`/readyz`、`/healthz` 探活；`gateway.apikv.com/` 404 是预期。
- 502/403 先查 `targets.siteId`，不要先动 WAF。

