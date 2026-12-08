# kubernetes

单控制面 Kubernetes 集群的**安装器 + 组件库**。从裸机装到可用集群，再把集群之上的组件
（可观测、数据库、缓存、网关路由）按统一契约装上去。

> 本仓库由原 `lens077/kubernetes`（安装器）与 `lens077/cloud-native-deploy`（组件部署资产）
> 于 2026-08-17 合并而来，cloud-native-deploy 的提交历史完整保留（按**旧路径**查询：
> `git log --full-history -- jaeger/manifests/04-deployment.yaml`）。

## 快捷运维入口

仓库根目录提供统一 Makefile，默认只显示帮助：

```bash
make help
make bootstrap-tools
make contracts
make cc-plan ENV=dev
make cc-apply ENV=dev CONFIRM=yes
make pangolin-check
```

完整参数、写操作确认、`remote-dev`、Pangolin 资源、operator token 与轮换手顺见 [`tools/MAKE-COMMANDS.md`](tools/MAKE-COMMANDS.md)。

当前开发网络策略：集群内使用 `pre`，机房 LAN 开发机使用 `gateway`，当前 Mac 使用 `remote-dev`（Mac → Pangolin resource → newt → K8s Gateway / node service）。

## 两个入口

```bash
# 1. 裸机 → 可用集群（containerd + Cilium eBPF + OpenEBS LVM + Gateway API）
sudo bash bootstrap/start.sh

# 2. 集群 → 装组件（交互多选；也可只装某一个）
sudo bash bootstrap/start.sh --only 80-components
bash components/grafana/install.sh          # 单个组件，任何有 kubectl+helm 的机器都能跑
```

## 目录

| 目录 | 职责 |
|---|---|
| [`bootstrap/`](bootstrap/) | 集群安装器。11 个阶段（预检 → 系统调优 → 运行时 → kubeadm → Cilium → 存储 → 组件 → 验收），配置集中在 `config.env`，断点续跑 |
| [`components/`](components/) | 集群之上的组件，一目录一组件，统一契约（见下） |
| [`infra/`](infra/) | Cilium / OpenEBS / LoadBalancer 的参考与进阶配置。**安装由 bootstrap 负责，不要直接跑这里的脚本** |
| [`archive/`](archive/) | 历史实验性目录（istio / higress / elastic-stack / longhorn 等），原样保留不维护 |

## 组件契约

每个 `components/<组件>/` 固定这几样，编排器按 `component.env` 发现组件：

```
component.env   元数据：命名空间/依赖/开关/就绪判据（编排器读它）
install.sh      幂等安装，helm 优先；既能被编排器调用，也能单独执行
values.yaml     values 模板，${SC_NAME} 等占位符由 install.sh 渲染
gateway/        Cilium Gateway API 路由（HTTPRoute / TLSRoute / TCPRoute）
examples/       CR 示例、客户端验证程序、被取代的旧方案
README.md       解决方案文档：定位 / 上游最佳实践 / **本集群取舍** / 暴露方式 / 验证 / 踩坑
```

`80-components.sh` 只做四件事：扫描 → 选择（依赖自动补选）→ 拓扑分层后并行调用各 `install.sh`
→ 就绪等待与凭据汇总。**编排器里没有任何 values。**

## 组件一览

| 组件 | 说明 | 暴露 |
|---|---|---|
| [metrics-server](components/metrics-server/) | `kubectl top` / HPA 的指标源 | — |
| [cert-manager](components/cert-manager/) | 自签根 CA + `global-ca-issuer` | — |
| [gateway](components/gateway/) | 共享 L7 入口 + **全仓路由约定** | 80/443 |
| [victoriametrics](components/victoriametrics/) | 指标后端 | `metrics.dev.test` |
| [loki](components/loki/) | 日志后端 | `logs.dev.test` |
| [jaeger](components/jaeger/) | 链路追踪（badger 本地卷；2026-09-03 起为 victoria-traces 的次选） | `jaeger.dev.test` |
| [opentelemetry](components/opentelemetry/) | OTLP 统一入口，pipeline 按后端动态生成 | 集群内 |
| [tetragon](components/tetragon/) | eBPF 运行时安全观察（三节点，仅 `ecommerce` 进程与 audit-only 策略事件） | 集群内 |
| [grafana](components/grafana/) | 观测门面，数据源自动预置 | `grafana.dev.test` |
| [dragonflydb](components/dragonflydb/) | Redis 协议缓存主力（**原生 TLS**，2026-08-20 起证书 cert-manager 签） | TCPRoute `:6380`(TLS) |
| [kafka](components/kafka/) | Strimzi 算子 | LoadBalancer（不走网关） |
| [meilisearch](components/meilisearch/) | 已退役；仅保留显式人工回滚安装能力，默认关闭 | — |
| [minio](components/minio/) | S3 对象存储（pgsty/silo） | `minio-ui` / `s3` |
| [argo](components/argo/) | ArgoCD (GitOps) | `argocd.dev.test` |
| [external-secrets](components/external-secrets/) | ESO：凭据后端（定稿集群内 OpenBao，`ESO_STORE`）→ k8s Secret（密钥不入 Git/明文）；VPS Vault 仅作可选集群外副本 | — |
| [kured](components/kured/) | 维护窗口内自动重启 | — |
| [vpa](components/vpa/) | 只装 recommender：出 `resources` 推荐值，不自动改 Pod | — |
| [newt](components/newt/) | Pangolin 隧道客户端，把集群服务暴露到 `*.apikv.com` | 纯出站 |
| [redis](components/redis/) | 官方 OSS Redis + 原生 TLS（技术验证；**2026-08-20 已 scale 0 关停留备**，缓存主力回 dragonflydb） | TCPRoute `:6380` |
| [tempo](components/tempo/) | Grafana Tempo 链路后端（评估期，与 jaeger 并存） | `tempo.dev.test` |
| [seata](components/seata/) | 事务协调器 TC（技术验证；ecommerce 走 Outbox+Saga 不依赖它） | TCPRoute `:8091` |
| [okteto](components/okteto/) | 内环开发 CLI —— **本机组件，不往集群装东西** | — |
| [victoria-logs](components/victoria-logs/) | VictoriaLogs 日志后端（拍板替 loki，双写过渡期并存） | 集群内 `:9428` |
| [vector](components/vector/) | 容器日志采集 + VRL PII 脱敏（替 fluent-bit，双写期并存） | — |
| [clickhouse](components/clickhouse/) | 埋点 OLAP 单节点（官方镜像 StatefulSet，内存帽 1.2G） | 集群内 `:8123/:9000` |
| [openfga](components/openfga/) | ReBAC 授权（store=CNPG pg-main 独立库） | 集群内 `:8080` |
| [openbao](components/openbao/) | 凭据后端（ESO 同步；**重启需手工 unseal**） | 集群内 `:8200` |
| [trust-manager](components/trust-manager/) | CA bundle 分发（global-root-ca → 各 ns ConfigMap） | — |
| [kyverno](components/kyverno/) | 准入 policy（audit 先行 14 天零误报再 enforce） | — |
| [keda](components/keda/) | 事件驱动扩缩（cron/prometheus scaler 先行） | — |
| [argo-rollouts](components/argo-rollouts/) | 金丝雀控制器（流量切分待服务发现改造） | — |
| [spegel](components/spegel/) | 节点间 P2P 镜像缓存（实测 8.8s→102ms 命中） | NodePort `:30021` |
| [victoria-traces](components/victoria-traces/) | VictoriaTraces 链路后端（2026-09-03 起替 jaeger 为默认；Grafana 用 jaeger 数据源读） | `traces.dev.test` |
| [vmalert](components/vmalert/) | 告警规则评估（`rules/*.yml`：ecommerce 自写 14 条 + CNPG + 链路自检） | `vmalert.dev.test` |
| [alertmanager](components/alertmanager/) | 告警路由/抑制/静默，唯一 receiver 是告警桥 | `alerts.dev.test` |
| [alert-bridge](components/alert-bridge/) | 告警桥：Alertmanager/Bugsink webhook → ntfy + JSON 日志 | 集群内 `:9099/:9199` |
| [gatus](components/gatus/) | 合成监控：公网入口 / 集群内后端 / 「数据真的到了吗」探针 | `status.dev.test` |
| [healthchecks](components/healthchecks/) | 死人开关：备份/CronJob 到点不 ping 就告警 | `hc.dev.test` |
| [bugsink](components/bugsink/) | 错误追踪（Sentry 协议），issue 经告警桥推 ntfy | `bugsink.dev.test` |
| [kruise](components/kruise/) | OpenKruise ImagePullJob —— **❌ 2026-08-20 实测否决已卸载**（webhook 冻结集群） | — |

域名后缀由 `bootstrap/config.env` 的 `CLUSTER_DOMAIN` 控制（默认 `dev.test`）。
2026-08-20 选型定稿新增 12 组件的部署验证记录与坑册见 [`DEPLOY-RECORD-2026-08-20.md`](DEPLOY-RECORD-2026-08-20.md)。
观测/告警/运维保障层（VM/VL/VT、OTel、Vector、vmalert、Alertmanager、告警桥、gatus、healthchecks、bugsink）
如何互相接线、怎么验证每一段，见 [`OBSERVABILITY-INTEGRATION.md`](OBSERVABILITY-INTEGRATION.md)；
这批能力来自旧 node3 Pigsty 的配置备份，见 `backup/pigsty-node3-20260921/observability/`；当前恢复入口以 `bootstrap/config.hosting.env` 与 `bootstrap/start.sh` 为准。

**接手 k1/k2/k3 先读 [`HANDOFF-2026-09-22.md`](HANDOFF-2026-09-22.md)**（主机改名对照、阻塞项、改过的文件清单），逐项恢复记录见 [`RECOVERY-STATUS-2026-09-22.md`](RECOVERY-STATUS-2026-09-22.md)。

## 集群特性（组件配置的前提）

单控制面 + 2 工作节点（k1 控制面并承载工作负载，k2/k3 工作节点）、amd64（Ubuntu 26.04，内核 7.0）、**Cilium eBPF 完全替代 kube-proxy**、Gateway API v1.6.1
（10 个 CRD 全装，TCPRoute 可用）、OpenEBS LVM 本地卷（有节点绑定特性）、内存偏紧。
Cilium 的当前 values、机器相关调优与在线升级手顺见 [`bootstrap/CILIUM.md`](bootstrap/CILIUM.md)。

每个组件 README 的「本集群取舍」一节，记录的就是在这些约束下**为什么这么配**。

## 相关文章

组件 README 写的是「怎么配、为什么这么配」；下面这些文章写的是**踩坑过程**——一个配置为什么长成现在这样，往往是先被某个问题打了一顿。

**ArgoCD 入口**

- [给 ArgoCD 换 TLS 入口：Cilium Gateway、TLSRoute 与一个绕不过的 ALPN 坑](https://blog.apikv.com/blog/argocd-tls-entrypoint/) —— `components/argo` 的 `mode-tls.sh` / `mode-http.sh` 两种模式，就是这篇文章里那场排查的产物。核心结论：TLS 改造解决加密与证书，解决不了原生 gRPC，后者只能靠 L4 passthrough。

**镜像分发**

- [镜像拉取从 8.8 秒到 102 毫秒，然后我把整个 80 阶段搞挂了：Spegel P2P 缓存的三个默认值](https://blog.apikv.com/blog/spegel-p2p-image-cache/) —— `components/spegel` 的 `containerdMirrorAdd: false` 与 certs.d 归属，是这篇文章里那次 `ImagePullBackOff` 事故的产物。三个默认值：接管 certs.d 会挪走镜像站、hostPort 30020 撞 NodePort 范围、关掉它不能用 `hostPort: 0`。

**可观测链路**

- [Kubernetes 部署 OpenTelemetry Collector 到后端示例](https://blog.apikv.com/blog/otel-collector-on-kubernetes/) —— 早期用 otel-collector 导出到 Jaeger 的做法。**注意**：当前 `components/opentelemetry` 已改为 metrics / logs / traces 分别写入集群内 VictoriaMetrics / VictoriaLogs / VictoriaTraces，不再导出到集群外的 Jaeger；另注意容器 stdout 不走这个 Collector，由 Vector DaemonSet 直接写 VictoriaLogs。这篇文章读作演进起点，不是现状。
- [Kubernetes 安装 Jaeger Operator](https://blog.apikv.com/blog/jaeger-operator-on-kubernetes/) —— 用 Operator 装 Jaeger v1。**注意**：`components/jaeger` 现在用的是 Jaeger v2 all-in-one + badger 本地卷，且 2026-09-03 起已被 `components/victoria-traces` 取代为次选；Operator 方案本文没有采用。
- [DevOps 开发与运维的可观测性应用实践](https://blog.apikv.com/blog/golang-opentelemetry-observability/) —— Go 侧的 OTel 埋点，对应 `components/opentelemetry` 的客户端部分。

**GitOps 与凭据**

- [GitOps 篇 01：用 Gitleaks 阻止凭据进入 Git 历史](https://blog.apikv.com/blog/%E5%85%A8%E6%A0%88%E7%94%B5%E5%95%86%E5%BE%AE%E6%9C%8D%E5%8A%A1/gitops%E7%AF%87-01-gitleaks%E9%98%BB%E6%AD%A2%E5%87%AD%E6%8D%AE%E8%BF%9B%E5%85%A5git%E5%8E%86%E5%8F%B2/) —— 凭据在进入 Git 之前就该被拦下；集群侧对应的存储是 `components/openbao` + `components/external-secrets`。
- [把静态站发到三个地方：Cloudflare、EdgeOne 与 Kubernetes 的 GitOps 流水线](https://blog.apikv.com/blog/virgo-three-origin-delivery/) —— 用 ArgoCD 管一个真实站点的三地发布。

**公网入口**

- [把家里的 Mac 接到公网：Pangolin 服务端部署与 Newt 自启动实战](https://blog.apikv.com/blog/pangolin-macos-newt-launchd/) —— `components/newt` 的对端：Pangolin 服务端怎么部署、Newt 怎么自启。

> 其余涉及 Cilium CNP、AppArmor、Pangolin WAF 的文章讲的是**另外的集群**（kubeadm 三节点 arm64 的 control-tower、三节点 k3s），与本仓的 amd64 单控制面集群不是同一套，不在此列——技术可借鉴，配置不可照搬。

## 验收

```bash
sudo bash bootstrap/start.sh --verify
```

除了控制面/CNI/存储的常规复检，还包含三个冒烟测试：PVC 读写、LoadBalancer L2 通告、
**可观测链路打点→后端查回**（往 OTel Collector 打真 OTLP 指标/日志/链路，再分别从
VictoriaMetrics / Loki / Jaeger 查回来，只校验实际启用的后端）。

## 许可证

[MIT](LICENSE)
