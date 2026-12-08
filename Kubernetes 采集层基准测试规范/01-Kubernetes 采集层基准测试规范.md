# Kubernetes 采集层基准测试规范
## LoongCollector vs OpenTelemetry Collector vs Fluent Bit

**项目类型：** Observability Engineering / Collector Benchmark  
**测试范围：** Kubernetes 日志采集层  
**候选组件：** LoongCollector、OpenTelemetry Collector、Fluent Bit  
**执行方式：** Agent 驱动、分阶段验证、证据优先  
**执行原则：** Read-only Discovery → Design Review → Controlled Benchmark → Evidence Analysis → Recommendation

---

# 1. 项目背景

当前基础设施已经部署了一套可观测性系统：

| 能力 | 当前组件 |
|---|---|
| 日志存储 | VictoriaLogs |
| 指标存储 | VictoriaMetrics |
| 链路追踪 | VictoriaTraces |
| 性能剖析 | Pyroscope |
| 数据采集 | OpenTelemetry Collector |
| 可视化 | Grafana |
| 消息队列 | Kafka |
| 部署管理 | Argo CD |
| Kubernetes | containerd + Helm + GitOps |

当前目标不是重新建设一套 ELK，而是验证不同 Collector 在 Kubernetes 采集层的实际表现。

本次测试不改变现有可观测性系统的生产职责，不替换任何现有组件。

## 1.1 核心目标

通过统一测试条件，回答：

1. 哪个 Collector 的日志采集吞吐量更高？
2. 哪个 Collector 的 CPU、Memory 消耗更低？
3. 哪个 Collector 在高并发日志输入下更稳定？
4. 哪个 Collector 的日志丢失率更低？
5. 哪个 Collector 的背压和磁盘缓冲机制更可靠？
6. 哪个 Collector 的 Kubernetes 元数据注入更完整？
7. 哪个 Collector 对 Go、Rust 应用日志支持更好？
8. 哪个 Collector 更容易接入现有 VictoriaStack？
9. 哪个 Collector 更适合 GitOps 管理？
10. 是否应该采用单一 Collector，还是采用多 Collector 分工架构？

## 1.2 非目标

本次不进行：

- Elasticsearch 集群建设。
- Kafka 集群重建。
- VictoriaStack 替换。
- 现有生产 OTel Collector 替换。
- 现有生产日志 Pipeline 修改。
- 生产节点压力测试。
- 未经批准的 Argo CD Application 修改。
- 未经批准的 Git Commit、Push、Deploy。
- 以厂商宣传数据代替实际测试结果。

---

# 2. 执行安全边界

这是本项目的强制要求。

当前 Kubernetes 环境存在以下已知风险：

- 生产与测试环境尚未充分隔离。
- Control Plane 只有一个。
- node3 同时承担 Control Plane 和 Worker 职责。
- node3 还承担其他基础设施工作负载。
- Pangolin 控制器也部署在该服务器上。

因此，禁止 Agent 直接在生产环境进行高负载压测。

## 2.1 安全要求

| 操作 | 权限 |
|---|---|
| kubectl get / describe | 允许 |
| Helm list / get values | 允许 |
| Argo CD 状态读取 | 允许 |
| 查询现有 Collector 配置 | 允许 |
| 创建本地测试配置 | 允许 |
| 创建独立测试 Namespace | 需要审批 |
| 创建 DaemonSet | 需要审批 |
| 创建压力测试 Pod | 需要审批 |
| 修改生产 Collector | 禁止 |
| 修改生产 Kafka | 禁止 |
| 修改生产 VictoriaStack | 禁止 |
| 修改节点调度和污点 | 禁止 |
| Git Commit / Push | 未经批准禁止 |
| Argo CD Sync | 未经批准禁止 |
| 删除现有资源 | 禁止 |

如果没有独立测试节点或独立测试集群：

1. 先完成只读环境调查。
2. 输出资源可用性报告。
3. 提出独立测试环境方案。
4. 停止等待人工审批。

不得为了完成测试而挤占生产节点资源。

## 2.2 停止条件

遇到以下情况立即停止：

- 节点 CPU 持续异常升高。
- 节点 Memory 或磁盘压力异常。
- Kubernetes API Server 出现明显延迟。
- 现有业务 Pod 出现异常重启。
- Kafka Consumer Lag 明显增加。
- VictoriaLogs 写入延迟异常。
- 生产告警出现新增异常。
- 测试流量进入非预期业务 Topic 或存储。

测试必须具备明确的停止开关和资源清理方案。

---

# 3. 候选组件

## 3.1 LoongCollector

项目：

https://github.com/alibaba/loongcollector

重点验证：

- Kubernetes 容器标准输出采集。
- containerd 日志采集。
- Kubernetes 元数据注入。
- 多行日志处理。
- SPL 数据处理能力。
- Pipeline 隔离能力。
- 本地缓冲和背压。
- OTLP 接收能力。
- 实际可用的输出插件。
- eBPF 相关能力及其内核限制。

特别注意：

不能将 LoongCollector 宣传的单机吞吐量直接作为测试结论。

必须确认当前发布版本的插件能力、架构支持、内核要求和输出协议。

## 3.2 OpenTelemetry Collector

项目：

https://github.com/open-telemetry/opentelemetry-collector

重点验证：

- filelog Receiver。
- OTLP Receiver。
- Kubernetes Attributes Processor。
- Memory Limiter Processor。
- Batch Processor。
- Retry / Queue。
- OTLP Exporter。
- 自监控指标。
- Logs、Metrics、Traces 数据兼容性。

必须区分 Core 和 Contrib Distribution。

实际测试应使用包含所需组件的明确发行版本，并记录每个组件的稳定性状态。

## 3.3 Fluent Bit

项目：

https://github.com/fluent/fluent-bit

重点验证：

- Tail Input。
- Kubernetes Filter。
- Parser。
- Multiline Parser。
- Filesystem Buffering。
- Backpressure。
- Retry。
- Prometheus Metrics。
- OTLP Output（验证实际版本支持情况）。

重点评估它作为轻量级 Kubernetes 日志 Agent 的资源效率。

## 3.4 能力边界

三个组件不是完全相同的产品。

本次需要分别比较：

A. Kubernetes 容器日志采集能力。

B. 日志处理能力。

C. OTLP 遥测数据接收和转发能力。

D. Metrics / Traces 等非日志信号能力。

E. 故障恢复和缓冲能力。

不允许因为某个组件不具备某项能力，就通过大量额外插件人为补齐后，再把结果描述为原生能力。

---

# 4. Phase 0：只读环境调查

**目标：在部署任何测试组件前，确认真实基础设施状态。**

## 4.1 Kubernetes 环境

收集：

- Kubernetes 版本。
- Node 数量。
- Node CPU / Memory。
- Node 架构。
- Node OS。
- containerd 版本。
- 节点磁盘空间。
- 节点磁盘类型。
- 节点污点和标签。
- 当前节点负载。
- 可用测试节点。
- 当前 Namespace。
- 当前 DaemonSet。
- 当前资源请求和限制。

建议命令：

```bash
kubectl version
kubectl get nodes -o wide
kubectl describe nodes
kubectl get pods -A -o wide
kubectl get daemonsets -A
kubectl get statefulsets -A
kubectl get deployments -A
kubectl top nodes
kubectl top pods -A
```

如果 metrics-server 不可用，明确记录，不得伪造资源指标。

## 4.2 当前可观测性系统

调查：

- OTel Collector 部署模式。
- Collector 镜像及版本。
- 当前 Receivers。
- 当前 Processors。
- 当前 Exporters。
- 当前 Pipeline。
- VictoriaLogs 部署状态。
- VictoriaLogs 写入入口。
- VictoriaMetrics 查询入口。
- VictoriaTraces 接入协议。
- Kafka Topic 和现有流量。
- Grafana 数据源。
- 当前日志采集路径。

不得直接读取或输出 Secret、密码、Token、证书私钥。

## 4.3 输出调查报告

文件：

```text
reports/phase-0-environment-discovery.md
```

必须包含：

1. 环境拓扑。
2. 当前 Collector 架构。
3. 资源可用性。
4. 测试隔离条件。
5. 风险清单。
6. 缺失信息。
7. 是否允许进入 Phase 1。

**验收条件：** 没有确认安全的测试运行位置，不得继续部署。

---

# 5. Phase 1：测试架构设计

## 5.1 基本架构

建立独立的 Benchmark Namespace：

```text
observability-benchmark
```

逻辑结构：

```text
Kubernetes Test Workload
          |
          v
    Log Generator
          |
          v
  Container stdout/stderr
          |
          v
  +-------+--------+
  |       |        |
  v       v        v
 Loong   OTel   Fluent Bit
 Collector Collector
  |       |        |
  +-------+--------+
          |
          v
   Controlled Sink
          |
          v
   Benchmark Analyzer
          |
          v
   Metrics / Reports
```

三套 Collector 必须分别采集相同的测试数据。

不要让三个 Collector 互相转发。

不要让其中一个 Collector 负责额外的数据清洗工作。

不要让不同 Collector 使用不同的日志源。

## 5.2 测试模式

分为两种模式：

**模式 A：并行采集模式**

三套 Agent 同时读取相同日志源。

优点：测试输入完全一致。

缺点：三个 Agent 都会产生 I/O 竞争，不能直接用于单 Agent 资源效率的最终结论。

**模式 B：独立重复模式**

每次只启动一个 Collector，使用相同数据集、相同资源条件、相同测试时长。

优点：更适合比较单个 Agent 的资源消耗和性能上限。

最终评分以模式 B 为主，模式 A 用于检查并行运行时的稳定性和数据一致性。

## 5.3 公平性原则

三个 Collector 必须满足：

- 相同 Node。
- 相同 CPU 架构。
- 相同容器运行时。
- 相同日志文件。
- 相同日志格式。
- 相同输入速率。
- 相同测试时间。
- 相同资源限制。
- 相同输出端。
- 相同网络条件。
- 相同数据保留要求。

每个 Collector 都应分别测试默认合理配置和优化配置。

不允许一个使用默认配置，另一个经过大量人工调优后直接比较。

---

# 6. Phase 2：构建标准测试数据集

需要建立一个确定性日志生成器。

优先使用 Go 实现，便于控制并发、日志大小、速率和序列号。

## 6.1 日志类型

构造以下数据：

| 类型 | 占比 | 目的 |
|---|---:|---|
| JSON INFO | 45% | 常规结构化日志 |
| JSON WARN | 15% | 字段解析 |
| JSON ERROR | 10% | 异常日志 |
| Plain Text | 10% | 非结构化日志 |
| Multiline Stacktrace | 10% | 多行处理 |
| Large Payload | 5% | 大日志处理 |
| Unicode | 5% | 中文及特殊字符 |

## 6.2 日志格式

示例：

```json
{
  "benchmark_id": "collector-benchmark-001",
  "run_id": "run-0001",
  "sequence": 100001,
  "timestamp": "2026-12-08T06:30:00.000Z",
  "level": "INFO",
  "service": "order-service",
  "environment": "benchmark",
  "message": "order created",
  "trace_id": "0123456789abcdef0123456789abcdef",
  "span_id": "0123456789abcdef",
  "payload_size": 512
}
```

每条日志必须具备：

- 唯一 sequence。
- 固定 run_id。
- 固定 benchmark_id。
- 生成时间。
- 数据类型。
- 可验证的内容摘要。

建议使用确定性数据生成规则。

## 6.3 测试负载

采用逐级递增的方式：

| 档位 | 输入速率 | 单条大小 | 持续时间 |
|---|---:|---:|---:|
| L1 | 1 MB/s | 512 B | 10 min |
| L2 | 5 MB/s | 512 B | 10 min |
| L3 | 10 MB/s | 512 B | 10 min |
| L4 | 25 MB/s | 1 KB | 10 min |
| L5 | 50 MB/s | 1 KB | 10 min |
| L6 | 100 MB/s | 1 KB | 5 min |

以上是目标负载档位，不是对现有集群承载能力的判断。

必须先在独立测试环境中测量实际可用容量。

如果环境无法承受某个档位，应记录为未执行，不得把未执行解释为组件性能不足。

每个档位至少重复三次。

正式比较前先进行预热。

---

# 7. Phase 3：核心性能测试

## 7.1 Throughput

指标：

- Input Bytes/s。
- Input Records/s。
- Output Bytes/s。
- Output Records/s。
- Maximum Sustained Throughput。
- Processing Latency。

重点：

不能只看 Collector 自己报告的输入量。

必须使用最终 Sink 确认实际收到的数据量。

## 7.2 CPU

记录：

- 平均 CPU。
- P95 CPU。
- 最大 CPU。
- CPU Core Consumption。
- CPU Time per Million Records。

统一转换为 Core 使用量。

## 7.3 Memory

记录：

- RSS。
- Working Set。
- 平均 Memory。
- P95 Memory。
- 峰值 Memory。
- 内存增长趋势。

特别关注高负载下是否存在持续增长的内存占用。

## 7.4 Data Loss

这是最重要的指标之一。

计算：

```text
Expected Records = Generator Records

Received Records = Sink Records

Missing Records = Expected Records - Received Records

Duplicate Records = Received Records - Unique Sequence Count
```

分别统计：

- 丢失记录数。
- 重复记录数。
- 缺失 Sequence。
- 输出错误。
- 解析失败。
- 非预期字段丢失。

注意：

日志采集通常不是端到端 exactly-once 系统。

不能因为某个组件支持重试，就直接宣称数据不会丢失或不会重复。

## 7.5 Latency

测量：

```text
Ingestion Latency = Sink Receive Time - Generator Timestamp
```

输出：

- P50。
- P90。
- P95。
- P99。
- Maximum。

必须说明时钟同步误差和时间戳精度。

建议同时记录本地接收时间和生成时间。

---

# 8. Phase 4：可靠性测试

本阶段不能只测试正常工作情况。

## 8.1 Output Backpressure

模拟 Sink 暂停接收。

观察：

- Collector 是否继续读取日志。
- 是否触发内存缓冲。
- 是否写入磁盘缓冲。
- 是否出现丢失。
- 是否产生重试。
- 是否出现积压。
- 恢复后是否能够追赶。

记录缓冲区增长曲线。

## 8.2 Sink 网络中断

模拟输出端短暂不可用。

分别测试：

- 30 秒。
- 60 秒。
- 180 秒。

恢复后检查：

- 数据是否补传。
- 是否重复。
- 是否有永久性丢失。
- 是否出现无限重试。
- 是否造成 Agent 崩溃。

## 8.3 Collector Restart

执行受控重启。

检查：

- Checkpoint。
- 文件读取位置。
- 已发送数据。
- 未发送数据。
- 重启后重复数据。
- 日志轮转期间的采集情况。

## 8.4 Node / Pod 故障

只在独立测试环境进行。

测试：

- Collector Pod 被删除。
- Collector 容器重启。
- 日志文件轮转。
- 日志源短暂不可读。
- 磁盘缓冲空间接近上限。

记录故障恢复时间和数据完整性。

---

# 9. Phase 5：Kubernetes 适配能力

重点测试以下场景：

| 测试场景 | 验收内容 |
|---|---|
| Pod 自动发现 | 新建 Pod 后自动采集 |
| Namespace 元数据 | Namespace 正确 |
| Pod 元数据 | Pod Name、UID 正确 |
| Container 元数据 | Container Name 正确 |
| Node 元数据 | Node Name 正确 |
| Labels | 指定标签正确 |
| Annotations | 指定注解按规则处理 |
| Pod 删除 | 不产生持续的无效元数据 |
| Pod 重建 | 能识别新 Pod UID |
| 多容器 Pod | 容器日志正确区分 |
| 日志轮转 | 不遗漏、不重复 |
| 多行堆栈 | 按规则正确合并 |

必须注意 Kubernetes 元数据注入可能引入额外开销。

因此：

1. 先测试不启用元数据注入的基础性能。
2. 再测试启用元数据注入的性能。
3. 对比两组结果。
4. 计算元数据处理的额外 CPU 和 Memory 成本。

---

# 10. Phase 6：Go / Rust 应用兼容性

使用真实语言运行时生成日志。

## Go

测试：

- slog JSON。
- 标准 log。
- Panic Stacktrace。
- Error Wrapping。
- Trace Context。
- 高频日志。

## Rust

测试：

- tracing。
- tracing-subscriber JSON。
- tracing-error。
- Panic Hook。
- Backtrace。
- Span Context。

## React

测试：

- 前端结构化日志。
- 请求 ID。
- Trace Context。
- 浏览器异常事件。

React 浏览器日志不能直接等同于 Kubernetes 容器 stdout。

需要分别测试浏览器端遥测与 Node.js SSR 或后端容器日志，不得混为一谈。

验收：

- 不丢失关键字段。
- 不破坏 Trace ID。
- 不错误合并多行日志。
- 不破坏 Unicode。
- 不错误识别日志级别。

---

# 11. Phase 7：VictoriaStack 集成验证

完成独立 Sink 测试后，再验证真实后端兼容性。

目标：

| 数据 | 后端 |
|---|---|
| Logs | VictoriaLogs |
| Metrics | VictoriaMetrics |
| Traces | VictoriaTraces |
| Profiles | Pyroscope |

优先采用标准协议。

必须逐项验证：

1. Collector 是否原生支持目标 Exporter。
2. 是否需要 HTTP 兼容接口。
3. 是否需要额外转换。
4. 是否存在字段映射差异。
5. 是否会丢失资源属性。
6. 是否保留 Trace Context。
7. 是否支持重试和缓冲。

对于 VictoriaLogs：

先确认对应版本支持的日志写入协议，再配置三个 Collector 的输出。

不允许仅仅因为某个组件支持 OTLP，就认定它已经兼容 VictoriaLogs 的全部日志数据模型。

Kafka 作为可选实验项：

- 测试 Kafka Output。
- 测试 Topic 分区。
- 测试 Consumer Lag。
- 测试积压和恢复。
- 验证消息重复和丢失。

不修改现有生产 Topic。

---

# 12. Phase 8：GitOps 与运维复杂度

每套组件都需要独立部署配置。

推荐目录：

```text
observability-benchmark/
├── README.md
├── docs/
│   ├── architecture.md
│   ├── methodology.md
│   ├── safety.md
│   └── acceptance.md
├── workloads/
│   ├── generator/
│   └── sink/
├── collectors/
│   ├── loongcollector/
│   ├── otel-collector/
│   └── fluent-bit/
├── scenarios/
│   ├── throughput/
│   ├── backpressure/
│   ├── restart/
│   ├── rotation/
│   └── metadata/
├── dashboards/
├── scripts/
├── reports/
│   ├── phase-0-environment-discovery.md
│   ├── phase-1-architecture.md
│   ├── performance.md
│   ├── reliability.md
│   ├── compatibility.md
│   └── final-recommendation.md
└── results/
    ├── raw/
    └── processed/
```

每个测试必须记录：

- Git Commit。
- Collector Image Digest。
- Collector Version。
- Kubernetes Version。
- 测试配置 SHA-256。
- 测试数据集版本。
- 测试时间。
- Node 信息。
- 测试档位。
- 测试结果。

禁止只保留最终汇总数据。

原始数据必须可追溯。

---

# 13. Phase 9：综合评分

采用 100 分制。

| 评价维度 | 权重 |
|---|---:|
| 数据完整性 | 20 |
| CPU 效率 | 10 |
| Memory 效率 | 10 |
| 持续吞吐量 | 10 |
| P99 延迟 | 10 |
| 故障恢复 | 15 |
| Kubernetes 适配 | 10 |
| OTel / VictoriaStack 兼容性 | 10 |
| GitOps 运维复杂度 | 5 |
| 总计 | 100 |

## 13.1 硬性门槛

以下任一情况发生，不能直接推荐进入生产：

- 核心场景出现无法解释的数据丢失。
- 无法恢复的积压。
- Collector 不稳定。
- Kubernetes 元数据严重错误。
- 无法控制资源消耗。
- 缺少必要的安全权限控制。
- 输出协议不满足现有架构需求。

数据完整性和可靠性是硬门槛，不能用高吞吐量抵消。

## 13.2 结果必须包含

每个组件分别给出：

- 原始测试结果。
- 三次重复测试的平均值。
- 标准差。
- P50 / P95 / P99。
- CPU / Memory。
- 吞吐量。
- 数据丢失率。
- 数据重复率。
- 恢复时间。
- 资源效率。
- 适用场景。
- 不适用场景。

不能只提供一个综合排名。

---

# 14. 最终架构决策

Agent 必须比较以下方案：

### 方案 A：统一 OTel Collector

由 OTel Collector 承担主要采集和处理职责。

适合强调标准化、跨厂商兼容和统一遥测数据模型的环境。

### 方案 B：LoongCollector + OTel Collector

LoongCollector 负责经过验证的 Kubernetes 容器日志及特定系统观测采集。

OTel Collector 负责 OTLP 接入、跨信号处理和标准化转发。

必须明确职责边界，防止重复采集。

### 方案 C：Fluent Bit + OTel Collector

Fluent Bit 负责轻量级日志采集。

OTel Collector 负责应用 Logs、Metrics、Traces 的统一接收和处理。

### 方案 D：保留现状

继续使用现有 OTel Collector。

只针对现有配置进行性能和可靠性优化。

Agent 必须给出：

1. 推荐方案。
2. 不推荐方案。
3. 选择理由。
4. 实际测试证据。
5. 资源成本。
6. 运维成本。
7. 迁移风险。
8. 回滚方案。

如果测试结果不足以支持明确选择，应输出证据不足，不允许强行给出胜者。

---

# 15. 分阶段执行与审批门禁

| 阶段 | 工作 | 完成条件 | 审批 |
|---|---|---|---|
| P0 | 环境只读调查 | 环境报告完整 | 不需要 |
| P1 | 架构与测试设计 | 测试方案可审查 | 需要 |
| P2 | 测试数据生成 | 数据集可复现 | 需要 |
| P3 | 单组件性能测试 | 基准结果完整 | 需要 |
| P4 | 可靠性测试 | 故障场景有证据 | 需要 |
| P5 | Kubernetes 适配 | 元数据验证通过 | 需要 |
| P6 | 应用兼容性 | Go/Rust 场景通过 | 需要 |
| P7 | VictoriaStack 集成 | 端到端链路验证 | 需要 |
| P8 | GitOps 评估 | 部署与回滚方案完整 | 需要 |
| P9 | 最终架构决策 | 决策报告完成 | 人工确认 |

每个阶段完成后：

1. 保存原始证据。
2. 生成阶段报告。
3. 检查验收标准。
4. 输出风险和未解决问题。
5. 等待下一阶段授权。

禁止 Agent 自动跨越审批门禁。

---

# 16. 最终交付物

必须完成：

1. 环境调查报告。
2. 测试架构图。
3. 三套 Collector 独立部署配置。
4. Go 日志生成器。
5. Controlled Sink。
6. 自动化测试脚本。
7. 压测结果原始数据。
8. CPU / Memory 对比图。
9. 吞吐量对比图。
10. P99 延迟对比图。
11. 数据完整性报告。
12. 故障恢复报告。
13. Kubernetes 元数据兼容性报告。
14. VictoriaStack 集成报告。
15. GitOps 部署方案。
16. 最终技术选型报告。

最终报告必须能够回答：

**如果今天需要在我的 Kubernetes 集群中选择一个日志采集器，我应该选择谁？为什么？**

回答必须引用本次实际测试数据，而不是引用厂商宣传数据。

---

# 17. Agent 最终执行指令

你是本项目的 Observability Engineering Agent。

你的首要任务不是安装软件，而是验证环境、识别风险、设计实验并确保结果可重复。

执行时必须遵守：

- Evidence First：所有结论必须有证据。
- Read-only First：先调查，再实施。
- No Production Mutation：不修改生产环境。
- Reproducible Benchmark：测试可重复。
- Fair Comparison：测试条件公平。
- Explicit Approval：涉及部署、资源消耗、GitOps 变更时必须等待审批。
- No Fabricated Results：未执行的测试不得生成虚假结果。
- No Premature Conclusion：不得在测试完成前决定最终方案。

**现在只允许执行 Phase 0：只读环境调查。**

完成后停止，输出：

1. 当前 Kubernetes 环境真实状态。
2. 当前 OTel Collector 配置与职责。
3. 测试环境隔离可行性。
4. 可用节点与资源容量。
5. 三个 Collector 的版本与架构兼容性调查。
6. 测试风险。
7. Phase 1 的实施建议。

不得部署任何组件，不得修改任何现有资源，不得提交或推送代码。

等待人工审批后再进入下一阶段。