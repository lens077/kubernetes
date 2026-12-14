---
name: 2026-12-08-tasks-status-over-checkbox
layer: decisions
status: proposed
description: 长期计划用状态头而非复选框，避免与 TODO.md 形成两套进度真相源
---

# 提案：tasks/ 用 Status 状态头而非复选框

## 提案

跨会话长期计划写在 `tasks/<slug>.md`，顶部用 `Status: planning|in-progress|done|blocked`
与 `Updated` 状态头；进度在文档内用普通列表，`done` 必须有「完成自检」段且每条带证据。
不在计划文档里放 `- [ ]` / `- [x]` 复选框。

## 验收标准

- `tools/verify-tasks.sh`（待随本提案落地） 校验状态头合法与索引一致。
- `harness` 的 `SELFCHECK` 检查把 `Status: done` 的计划拦住，缺完成自检即红。
- `PROGRESS-SRC` 门禁不因 `tasks/` 出现第二进度源而红。

## 风险

- 用户习惯复选框，状态头需要文档说明；已在 `AGENTS.md` 与 `tasks/README.md`（待随本提案落地） 写明。
- 状态漂移靠 `verify-tasks.sh` 与收尾契约兜底，不是自动感知。

