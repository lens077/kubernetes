---
name: safeline-poolsize-failopen
layer: project/kubernetes/edge
module: edge
description: SafeLine PoolSize 100 压垮 detector 导致误 403
---

# SafeLine PoolSize 100 压垮 detector 导致误 403

## 症状

`access.log` 出现大量 `DownstreamStatus:403`，业务请求被 WAF 拦截。

## 关键陷阱

SafeLine 虽配 fail-open，但 detector 线程池 100 会把连接压垮，fail-open 形同虚设。
根因是 `safeline.go` 的 `PoolSize 100`。

## 处理

`PoolSize 100→8`，备份 `safeline.go.bak-poolsize100-20261110`。
判据：近 3000 条 `access.log` 中 `DownstreamStatus:403` 为 0。

## 证据

- [log] `access.log` 403 计数。
- [metric] Gatus `public-edge/safeline-waf-liveness` 探 `/.git/config` 的 403 响应。

