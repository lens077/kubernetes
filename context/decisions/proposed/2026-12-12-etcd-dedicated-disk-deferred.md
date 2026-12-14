---
name: 2026-12-12-etcd-dedicated-disk-deferred
layer: decisions
status: proposed
description: 用户明确决定暂时不给 k1 加 SSD 做 etcd 独立盘；IO 根治方案挂起，改为软件侧缓解 + 基线监控
---

# 决策：暂不给 k1 加 SSD 做 etcd 独立盘

## 提案

用户提出是否给 k1 加 SSD 把 etcd 迁到独立盘，作为反复 IO 死锁的硬件根治方案。
本文件记录用户 2026-12-12 的明确决定：**暂时不执行**。

k1/k2/k3 集群反复出现 IO 死锁：单块机械盘 `dm-0` 在 controller/采集器重建缓存时被打到 100% util，
etcd commit 从 9ms 尖到 1.3s → apiserver 抖动 → 控制器 `leader election lost` / cilium-operator
`Gateway API CRD discovery timed out` → CrashLoop。因果链已坐实，见仓库根
`IO-STORM-BASELINE-2026-12-12.md`。

硬件根治方案是给 k1 加一块 SSD 把 `/var/lib/etcd` 迁到独立盘（k1 当前只有一块机械盘，
`ubuntu-lv` 148G 挂载 `/`，`openebs-vg` 是 loop 文件不是真盘，同盘再切 LV 无 IO 隔离意义）。
用户明确搁置该硬件变更，改为软件侧缓解 + 基线监控。

## 验收标准

**暂时不执行 etcd 独立盘 / 不加 SSD**，以软件侧缓解替代并保持基线可复核：

- 采集器降采样（`components/profiling/patches/collector-io-downsample.patch.yaml`、
  `components/opentelemetry-node/patches/hostmetrics-downsample.patch.yaml`）——已 apply，降低背景读盘。
- argocd-application-controller 调优（`components/argo/install.sh` 幂等 patch：reconciliation 300s /
  status processors 10 / resources limits）——降低全量 rebuild 频率与并发读盘。
- etcd 已 defrag（db 206MB → 60.8MB）并做快照备份。
- IO 基线存档（`IO-STORM-BASELINE-2026-12-12.md`）——下次 IO 抬头时按同口径采样，对比验证缓解效果。

## 风险

- **根因未消除**：单机械盘上的正反馈链仍在，IO 风暴会复发（2026-12-12 当天就观测到
  load 从 2 冲到 47、dm-0 100%）。软件侧只能削峰，不能根治。
- 复发时 controller/operator 会再次出现启动期超时型 CrashLoop（自愈，但重启计数累积）。

## 重新评估触发条件（满足任一则重启本决策）

1. IO 风暴频率上升到影响业务 SLA；
2. 软件侧缓解经基线对比证实无效（下次抬头时采集器仍进 top readers 且 dm-0 持续 100%）；
3. k1 有加 SSD 的硬件窗口（停机维护期）。

满足后走硬件变更流程：加盘 → LVM/挂载 `/var/lib/etcd` 到 SSD → 迁 data-dir → 校验 etcd 健康。
本仓 bootstrap 已有 `etcd 盘` 阶段（08-17 记录）可供参考。

## 考虑过的替代方案

- **立即加 SSD + 迁 etcd data-dir**：根治 IO 隔离，但属硬件变更 + 停机窗口，用户明确搁置。
- **同盘再切 LV 给 etcd**：伪隔离（抢同一磁头），无意义，排除。
- **仅靠采集器降采样**：已做，但 12-12 当天观测到新头部 gorse-worker 41MB/s，单靠削采集器不够；
  故叠加 argocd controller 调优。均属缓解，非根治。

## 相关

- `IO-STORM-BASELINE-2026-12-12.md`
- `.workbuddy/memory/2026-12-12.md`
