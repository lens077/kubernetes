---
name: target-siteid-localhost
layer: project/kubernetes/edge
module: edge
description: 502/403 先查 targets.siteId，别先动 WAF
---

# 502/403 先查 targets.siteId，别先动 WAF

## 症状

公网入口 502 或 403，直觉上怀疑 SafeLine/CrowdSec 拦截。

## 关键陷阱

target 的 `127.0.0.1` 是「该 site 的 localhost」，不是边缘主机 localhost。
`siteId=1` 的 `type=local` 才不经 newt、由边缘直连。实测多个入口 404/502 的根因是
target 被删或绑到错误 site，而非 WAF。

## 处理

先查 `targets.siteId` 与 `siteResources` 绑定，再查隧道日志，最后才查 WAF。

## 证据

- [command] node3 上 `python3 /root/check_sites.py` + Pangolin DB 查询。
- [log] `Started tcp proxy to ...` 出现才说明 newt 加载了新 target。

