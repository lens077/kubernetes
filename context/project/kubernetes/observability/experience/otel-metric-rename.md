---
name: otel-metric-rename
layer: project/kubernetes/observability
module: observability
description: OTel 改写指标名导致值守查询选错指标
---

# OTel 改写指标名导致值守查询选错指标

## 症状

值守看板用 `dragonfly_uptime_in_seconds` 查不到数据。

## 关键陷阱

OTel 会把该指标改名成 `_total`；`elasticsearch_cluster_health_status` 按 `color` label 取值 1。
选错指标会把服务当离线。

## 处理

值守用 `dragonfly_connected_clients`；ES 健康按 color label 判定。

## 证据

- [metric] OTel prometheus/middleware 抓取结果。

