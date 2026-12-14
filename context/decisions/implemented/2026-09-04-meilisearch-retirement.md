---
name: 2026-09-04-meilisearch-retirement
layer: decisions
status: implemented
description: 搜索链切到 Elasticsearch 后 Meilisearch 退役，安装器保留显式人工回滚入口但默认关闭
---

# 决策：Meilisearch 退役

## 问题

搜索链已切到 Elasticsearch，继续保留 Meilisearch 会在重装时复活一套不用了的索引服务，
占用 PVC 与端口 7700。

## 决策

- 卸载 StatefulSet、Service、ServiceAccount、ConfigMap、master-key Secret、两条 HTTPRoute、
  10 GiB PVC/PV 与 `search` namespace；全集群不再引用 `7700`。
- 保留 `components/meilisearch/` 作为人工回滚安装器，`ADDON_MEILISEARCH` 与 `DEFAULT_ENABLED` 均 false。
- `install.sh` 对旧 `components.selected` fail-closed，只有显式开关 + 重置阶段才放行。

## 考虑过的替代方案

- **整个删掉组件目录** — 失去回滚路径，重装后想恢复要重造清单。
- **只 scale 0** — PVC 仍在，重装选择逻辑仍会把它勾回来。

## 后果

- 重装不会复活组件；回滚需要显式 `MEILISEARCH_RETIREMENT_ROLLBACK=true`。

