# 长期计划索引

跨会话计划放在 `tasks/<slug>.md`。**唯一进度源是 `TODO.md`**，本目录用状态头而非复选框，
避免形成第二套进度视图（见 `context/decisions/proposed/2026-12-08-tasks-status-over-checkbox.md`）。

## 计划清单

| 计划 | 状态 | 最近更新 | 目标 |
|---|---|---|---|
| [host-metrics-unification.md](host-metrics-unification.md) | done | 2026-10-24 | 统一主机指标口径并迁移所有消费方 |
| [2026-12-24-crowdsec-edge-ban-reconcile.md](2026-12-24-crowdsec-edge-ban-reconcile.md) | done | 2026-12-24 | CrowdSec 客户端 nft 残留封禁对账：主机 timer + OTLP 指标 + Gatus 4 端点 + 经验沉淀 |

状态机：`planning` → `in-progress` → `done` / `blocked`。

## 新建计划

复制 `context/decisions/proposed/2026-12-08-tasks-status-over-checkbox.md` 里约定的结构：
顶部写 `> **Status**: \`planning\`` 与 `> **Updated**: YYYY-MM-DD`，正文含目标、验收标准、
范围边界、风险回退、进度、`done` 必带的「完成自检」段（每条带 `—— 证据`）。
在本表登记一行。

## agent 生命周期契约

> 规则写在 `.workbuddy/memory/MEMORY.md`（每次会话自动注入）与 `AGENTS.md`（跨工具共享基线）。

**开工**：读本表找计划 → 状态改 `in-progress` → `Updated` 改当日。

**收尾（缺一不算完成）**：

1. 计划文档：验收项补齐、`Status → done`、补「完成自检」（每条带证据）、更新 `Updated`。
2. 关联文档：按计划的「关联文档清单」逐项同步（`DOC-SYNC` 门禁会机械检查）。
3. 本索引：更新状态与最近更新。
4. `.workbuddy/memory/` 下当日日志：追加一条完成记录（append-only）。
5. `bash scripts/verify-context.sh` 与 `bash harness/bin/harness canary` 退出码 0。
