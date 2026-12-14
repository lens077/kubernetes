---
name: 2026-12-08-harness-adaptation
layer: decisions
status: implemented
description: 把 ecommerce 的 harness-kit 0.3.4 适配到集群仓：拓扑事实不受公网 IP 门禁、历史凭据不翻账、进度源唯一
---

# 决策：harness 从电商仓移植到集群仓必须按仓特性裁剪

## 问题

ecommerce 的 harness 有 16 项检查，其中 `PUBLIC-IP`（仓库不得有公网 IP）与
`SECRETS`（gitleaks 全历史 fail-closed）的前提是「业务服务仓 + 凭据已清理干净」。
本仓两条都不成立：节点 IP 是拓扑事实（node3 `193.112.22.183`），
历史凭据泄露 86 处已在 `TODO.md` 登记为未完成处置项。直接照抄会得到一个恒红门禁，
而恒红门禁和恒绿门禁一样没人看。另外 `harness-kit/bin/harness` 在 git 里存在但工作区被
宿主 safe-delete 移除，照抄目录会得到跑不起来的门禁。

## 决策

- 复制 `harness-kit/` 到 `harness/`，从 git 恢复 `bin/harness`，入口是本仓的 `scripts/verify-context.sh`。
- `PUBLIC-IP` 关闭：公网 IP 是 `context/team/topology.md` 的事实，不是泄露。
- `SECRETS` 关闭 kit 版：由仓库适配层 `secrets-current` 只拦**新增**明文特征；
  历史扫描保留给人工处置，不进提交门禁。
- `PROGRESS-SRC` 保留：进度源唯一是 `TODO.md`；`tasks/` 长期计划用 `Status:` 状态头而不放复选框。
- 新增 `DECISION-RECORDS`、`EMBED-CONTRACT`、`VERSION-PIN` 三项本仓适配检查。

## 考虑过的替代方案

- **原样照搬 ecommerce 配置** — `PUBLIC-IP` 与 `SECRETS` 立即恒红，团队会学会忽略门禁。
- **完全不接 harness，继续用 `.workbuddy/memory/MEMORY.md` 软规则** —
  记忆不是常驻进程加载的真相源，改代码时不会自动校验对应文档是否同步，用户的核心诉求落空。
- **把历史凭据一次性全清理再接门禁** — 正确的长期目标，但不能阻塞 harness 接入；
  两件事分开，`TODO.md` 保留清理项。

## 后果

- canary 必须从 git 恢复入口后才可能通过；这是接入验收的硬条件。
- 历史凭据仍需在 TODO 的清理项里单独处置，门禁只防新增，不宣称历史已安全。
- 每次改门禁脚本都要补 canary 探针并实跑；gate 的判据是注错会红。

