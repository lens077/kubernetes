---
name: crowdsec-bouncer-delete-side-effect
layer: project/kubernetes/edge
module: edge
description: cscli bouncers delete 会连带删同名活跃实例
---

# cscli bouncers delete 会连带删同名活跃实例

## 症状

删掉一个带 `@IP` 后缀的 bouncer 记录后，多个实例同时报 401/403。

## 关键陷阱

`name@<ip>` 孪生记录是反代后方的正常行为（`auto_created=True`），真正持 api key 的是无后缀那条。
`cscli bouncers delete "name@IP"` 会连带删同名活跃实例。

## 处理

不要清 `name@<ip>` 孪生记录；只按无后缀记录管理 api key。

## 证据

- [command] `cscli bouncers list` 看 `auto_created` 与 api key 归属。

