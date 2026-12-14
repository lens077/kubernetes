---
name: kruise-fail-closed-webhook
layer: project/kubernetes/components
module: components
description: kruise 全局 pod webhook 在单副本崩溃期冻结全集群 Pod 创建
---

# kruise 全局 pod webhook 在单副本崩溃期冻结全集群 Pod 创建

## 症状

启用 kruise 后，manager 单副本不可用的窗口内全集群新 Pod 卡在 Pending。

## 关键陷阱

fail-closed 的全局 pod webhook 在单副本 manager 崩溃时会冻结所有 Pod 创建。
这不是「组件没装好」，而是架构选型不成立。

## 处理

2026-08-20 实测否决并卸载，配置保持 `ADDON_KRUISE=false`。

## 证据

- [code] `bootstrap/config.env` 的 kruise 开关与 `DEPLOY-RECORD-2026-08-20.md`。

