---
name: harvest-selector-missing
layer: project/kubernetes/config-center
module: config-center
description: harvest 在配置无差异时跳过导致新环境建不出 selector
---

# harvest 在配置无差异时跳过导致新环境建不出 selector

## 症状

新环境的 Config Center selector 永远建不出来，服务拿到旧环境的配置。

## 关键陷阱

原 harvest 逻辑「selector 里没它就签」在配置无差异时会跳过，新环境永远不会被创建。

## 处理

改为「selector 里没它就签」并补 `tests/harvest_decision_test.py` 7 例；token-only 不再 put_key。

## 证据

- [code] `tools/config-center/harvest.py` 的 `service_action()` 决策函数。

