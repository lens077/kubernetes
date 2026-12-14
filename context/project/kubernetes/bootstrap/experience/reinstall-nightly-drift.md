---
name: reinstall-nightly-drift
layer: project/kubernetes/bootstrap
module: bootstrap
description: 重装时节点手改未回填导致漂移
---

# 重装时节点手改未回填导致漂移

## 症状

重装后某节点配置与仓库生成物不一致，验收阶段报漂移。

## 关键陷阱

节点上的自定义配置必须回填 `config.env` 或 `bootstrap/files/` 才不会随重装蒸发；
`/etc/containerd/certs.d/` 来自 `files/certs.d/` 整目录拷贝，`kubelet/config.yaml` 由 50 阶段生成。

## 处理

重装前做「节点现状 ↔ 仓库生成物 diff」，发现仓库外手改先回填。

## 证据

- [command] 重装准备清单见 `TODO.md` 2026-08-21 段。

