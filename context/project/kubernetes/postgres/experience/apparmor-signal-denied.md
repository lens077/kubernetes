---
name: apparmor-signal-denied
layer: project/kubernetes/postgres
module: postgres
description: 容器化 PG checkpoint signal 被 AppArmor 拦截卡在 crash recovery
---

# 容器化 PG checkpoint signal 被 AppArmor 拦截卡在 crash recovery

## 症状

PG 日志 `could not signal for checkpoint: Permission denied`，永久卡 `in crash recovery`。

## 关键陷阱

k1 的 containerd 2.3.4 默认 profile `cri-containerd.apparmor.d` 拒绝容器进程间 signal
（`signal=int` 被拒，peer=`cri-containerd.apparmor.d//&unconfined`），
PG 的 end-of-recovery checkpoint SIGINT 发不出。判据：`kill -0` 成功但 `kill -INT/-TERM` 全 EPERM + CapEff=0。

## 处理

`sts` pod securityContext 加 `appArmorProfile.type: Unconfined`（K8s 1.37 GA，旧注解废弃），重建 Pod。
放宽 liveness 无效可排除探针。通用手册见根目录 `APPARMOR-SIGNAL-RUNBOOK.md`。

## 证据

- [log] `journalctl -k | grep apparmor.*DENIED`。
- [command] 容器内 `kill -0 <pid>` 与 `kill -INT <pid>` 对比。

