# context/decisions/ — 决策记录

一个决策一个文件，**路径即状态**（`implemented/` `proposed/` `rejected/`），
`implemented/` 随交付事实同步改写，每条必须写「考虑过的替代方案」。

与 `harness-framework/canary-rationale.md` 的分工：日志按日期记事故与验证，这里记决策与替代方案。
改硬规则 / 门禁 / 真相源归属之前先读对应决策；没有就先建一条。

## 现行决策

| 决策 | 状态 | 管什么 |
|---|---|---|
| [2026-12-08-harness-adaptation.md](implemented/2026-12-08-harness-adaptation.md) | implemented | harness 从电商仓移植到集群仓的裁剪：公网 IP / 历史凭据 / 进度源 |
| [2026-12-31-local-config-source-of-truth.md](implemented/2026-12-31-local-config-source-of-truth.md) | implemented | 本地配置是线上配置唯一真相源（local-first）；改线上先改本地再 apply，LIVE-DRIFT 门禁比对 Helm 实配与本地 values |
| [2026-11-12-edge-migration-node3.md](implemented/2026-11-12-edge-migration-node3.md) | implemented | 边缘核心从 node1 迁到 node3，node1 退役边界 |
| [2026-09-04-meilisearch-retirement.md](implemented/2026-09-04-meilisearch-retirement.md) | implemented | Meilisearch 退役与人工回滚入口 |
| [2026-09-11-openbao-credential-source.md](implemented/2026-09-11-openbao-credential-source.md) | implemented | OpenBao + ESO 成为凭据真相源 |
| [2026-12-08-tasks-status-over-checkbox.md](proposed/2026-12-08-tasks-status-over-checkbox.md) | proposed | 长期计划用状态头而非复选框，避免第二进度源 |
| [2026-12-12-etcd-dedicated-disk-deferred.md](proposed/2026-12-12-etcd-dedicated-disk-deferred.md) | proposed | 暂不给 k1 加 SSD 做 etcd 独立盘，改软件侧缓解 + IO 基线监控；含重启评估触发条件 |
| [2026-12-14-control-plane-ha-deferred.md](proposed/2026-12-14-control-plane-ha-deferred.md) | proposed | P2 控制面 HA 成本收益评估：建议先做 API 层冗余 + 前置项，完整 stacked-etcd 三节点择窗口独立实施 |

## 格式

- 文件名：`YYYY-MM-DD-slug.md`（首次提出日期）。
- frontmatter `status:` 必须等于所在目录名。
- `implemented/`：`## 问题`、`## 决策`、`## 后果`、`## 考虑过的替代方案`。
- `proposed/`：`## 提案`、`## 验收标准`、`## 风险`、`## 考虑过的替代方案`。
- `rejected/`：`## 提案`、`## 否决理由`、`## 考虑过的替代方案`。
