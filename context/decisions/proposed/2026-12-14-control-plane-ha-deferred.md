---
name: 2026-12-14-control-plane-ha-deferred
layer: decisions
status: proposed
description: P2 控制面 HA 的成本收益评估；建议先做 API 层冗余与前置条件，完整 stacked-etcd 三节点作为独立项目择窗口实施
---

# 决策（评估中）：P2 控制面 HA

## 提案

把 k2/k3 提升为 control-plane，与 k1 组成三节点 stacked etcd 集群；前置 API 入口 VIP/负载均衡、
etcd 快照、逐台 `kubeadm join --control-plane`。预期收益是单节点卡顿不再导致整站 API 不可用。
本文件只做成本收益评估与分期建议，**尚未授权实施**。

## 现状实测（2026-12-14，非推测）

| 项 | 实测值 |
|---|---|
| 控制面 | 仅 k1 一个 control-plane；四个静态 Pod 均在 k1 |
| etcd | 单成员 `3b509a562d0ffd0c`（`https://10.10.21.161:2379/2380`），无 learner |
| API 入口 | `https://211.144.221.229:6443`（公网 NAT 到 k1），无内部 API VIP/LB |
| 证书 | apiserver.crt SAN 已含 k1/k2/k3、三节点内网 IP、`211.144.221.229`、`10.96.0.1`；**不含未来新 VIP** |
| 节点资源 | 三节点均 4 CPU / ~9.3GiB allocatable |
| 磁盘 | 三节点均单块 150G 机械盘（`ROTA=1`，Virtual disk），无 SSD |
| 内核 | k1/k2 `7.0.0-48`，**k3 `7.0.0-38`**（旧内核有 SIGHUP EPERM / AppArmor signal 前科） |
| 稳定性 | 近 41h 静态 Pod 重启：apiserver 7、etcd 9、controller-manager **104**、scheduler **100** |
| 既有约束 | `2026-12-12-etcd-dedicated-disk-deferred.md`：用户明确暂不加 SSD；Cilium `10.10.31.x` VIP 仅供 Service 且路由未确认 |

## 收益

1. **直接对治已发生的事故**：12-12 IO 风暴时 `211.144.221.229:6443` 从 Mac 完全 TLS handshake timeout；
   API 层多副本 + VIP 后，单节点卡顿不再等于整站 API 不可用。这是收益最大的一条。
2. **etcd 容错**：3 成员可容忍 1 个成员故障，leader 可迁离慢节点；单成员故障时集群直接失去写入能力。
3. **控制器有备用实例**：现在 scheduler/controller-manager 一旦 lease 丢失就无人接管
   （`control-plane-process.yml` 的 `ControlPlaneLeaderElectionLost` 注释已写明），HA 后可由另一节点接管。
4. **运维窗口**：内核升级、kubeadm 升级、节点维护可滚动进行，不必停 API。
5. **下游依赖面广**：kubectl、ArgoCD、CI、OTel/Cilium 都依赖 API；HA 降低全链路共振概率。

## 成本与风险

1. **API 入口是真正的大头，不是 kubeadm join**：公网 `211.144.221.229:6443` 的 NAT/防火墙转发不在本仓，
   改指向 VIP 需要云侧变更；所有 kubeconfig（`~/.kube/config`、各节点 `admin.conf`/`kubelet.conf`/
   `controller-manager.conf`/`scheduler.conf`、ArgoCD/CI）都要切换。新 VIP 若不在现有 SAN 里，
   还要 `kubeadm certs renew apiserver --cert-sans ...` 并分发证书。这一步的爆炸半径远大于加 etcd 成员。
2. **迁移期 quorum 风险真实存在**：1→2 成员时 quorum 是 2/2，任何一台掉线就是全集群写入中断；
   必须用 `etcdctl member add --learner` 观察一个完整复制周期再 promote，每一步前做快照，
   且不要在业务高峰操作。2→3 才进入可容忍单故障的 2/3。
3. **三节点同为机械盘，收益被相关性折扣**：12-12 曾 load 47、dm-0 100% util；stacked etcd 让控制面与
   etcd 共命运，若两个节点同时进入 IO 风暴就丢 quorum。IO 隔离（SSD）被搁置，等于 HA 的地基仍未加固。
4. **k3 内核落后**：`7.0.0-38` 上有自签发 SIGHUP EPERM panic 与容器 signal 被 AppArmor 拒绝的前科，
   提升为控制面前应先升到 `7.0.0-48`，否则新增一个更脆弱的控制面实例。
5. **运维复杂度上升**：3 份静态 Pod、3 个 etcd endpoint 的监控/备份/恢复演练、kubeadm 升级要逐一做；
   etcd 快照恢复是破坏性操作，必须事前演练。回滚涉及移除成员、清理 data-dir、回切 kubeconfig，
   不可能「秒退」。
6. **CI/门禁配套**：新增控制面节点后 `control-plane.yml` 的 Pod 正则已覆盖 `.*-k1|k2|k3` 形式，
   但 leader election 语义从「恒为 1」变成「恰有 1 个 leader」，现有规则
   `leader_election_master_status == 0` 会误报，需要同步改写。

## 验收标准（若决定实施）

- 三节点 `kube-apiserver`/`etcd`/scheduler/KCM 静态 Pod Running；`etcdctl member list` 三成员健康、quorum 2/3。
- API VIP/LB 健康检查覆盖三个 apiserver；停任一节点的 apiserver 与 etcd 后，API 写入仍成功且无 leader 空窗。
- 全部 kubeconfig 切到 VIP；apiserver 证书 SAN 含 VIP；公网入口验证通过。
- etcd 快照 + 恢复演练通过，回滚步骤书面化；维护窗口与值班安排明确。
- `leader_election_master_status` 规则改为多实例语义，P3 早期预警规则在注入压力下先于 CrashLoop 触发。

## 考虑过的替代方案

- **A. 只做 API 层冗余（建议先做）**：在 k2 上额外跑一个 `kube-apiserver` 静态 Pod 指向现有 k1 etcd，
  前面挂同一 VIP/LB。apiserver 近乎无状态，不触碰 etcd 成员与 quorum，就能拿到「单节点卡顿不再全站 API 不可用」
  这个最主要收益；etcd 仍是单点，但其抖动频率远低于 apiserver/controller 的重启频率。
  代价：非 kubeadm 标准路径（需手工静态 Pod + 证书 SAN），回滚只需撤 Pod 与 LB 后端。
- **B. 外部三节点 etcd**：隔离最彻底，但要额外三台主机/资源，成本显著高于 stacked 方案；当前资源条件下不现实。
- **C. 只给 k1 加 SSD、不组 HA**：已被 12-12 决策搁置；且只能缓解 IO，解决不了单节点故障本身。
- **D. 维持单控制面 + 只加监控（P3）**：成本最低，P3 已落地，能在链条早期报警；
  但 12-12 已证明单节点卡顿就是全站 API 不可用，报警不能替代可用性。

## 结论与建议

P2 值得做，但**不建议作为一个大爆炸式切换**：先做 A（API 层冗余）+ 前置项（k3 内核升级、etcd 快照常态化、
`leader_election` 规则改写），拿走大部分收益且几乎不动 quorum；完整三节点 stacked etcd 作为独立项目，
在 IO 基线复查给出结论或出现 SSD 硬件窗口后再择停机窗口实施。P3 已先行落地，不阻塞 P2 的分期决策。

## 相关

- `IO-STORM-BASELINE-2026-12-12.md`
- `context/decisions/proposed/2026-12-12-etcd-dedicated-disk-deferred.md`
- `components/vmalert/rules/control-plane-process.yml`、`control-plane-early-warning.yml`
- `.workbuddy/memory/2026-12-14.md`
