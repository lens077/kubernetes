# TODO

## 2026-12-31 · 阶段 0 止损、CCR 首次拉取入口与 OpenEBS 升级

- [x] **本地配置唯一真相源（local-first）落成 LIVE-DRIFT 门禁**：用户约定「改线上先改本地配置文件再 apply」写入 `AGENTS.md` 硬规则 8 + 决策 `context/decisions/implemented/2026-12-31-local-config-source-of-truth.md`；新增适配层 `harness/adapters/live-drift.sh`（tag `LIVE-DRIFT`）比对仓库声明 `HELM_CHART` 的 release 线上 `helm get values` 与本地 `values.yaml` 渲染结果，存量基线 `baselines/live-drift.baseline.txt`，canary 用假 helm 正反自检并隔离真实集群。回写线上实配到本地：vector / kyverno / external-secrets / tetragon（+spegel 补 prefer 键）；`verify-context.sh` 16/16、`harness doctor` lock 一致、`harness canary` 复跑验收。**待办**：openbao/spegel 两条基线待维护窗口重跑 install.sh 对齐；chart 版本漂移与非 Helm 对象未覆盖；ecommerce 仓 CNP 线上改动需回写其本地 `helm/files/zero-trust.yaml`。
- [x] **阶段 0 止损**：三节点 CCR `hosts.toml` 注入 Spegel `pull+resolve`；k3 hit 1→18、拦截归零、3 个 ImagePullBackOff Pod 自愈 Running；`bootstrap` 真相源同步（不放宽 destination policy）。
- [x] **CCR 首次拉取入口（方案 A）**：POC 四组对照证实 COS 签名不绑定 scheme；k1:8443 nginx 只重写 COS 302 Location 的 `http→https`，CA 下发三节点，真相源 digest 固定（`/Users/sumery/lens077/control-tower` commit `10d4565` 推 GitLab）；详见本地 POC 记录（components/ccr-mirror/POC-2026-12-31.md）。
- [x] **阶段 3 OpenEBS 4.5.1→4.6.2 + LVM 1.9.1→1.10.1**：14 LV COW 快照 + Helm/PV/CRD 备份；Helm rev3 deployed、5 Pod Ready、14 PV Bound、两库 SELECT 1；CRD `v1alpha1` 不变；G4 按用户裁决 15min 4/4 采样签收，隔一段时间再复测；`bootstrap` 版本与镜像 registry 真相源同步。
- [x] **G4 后续复测（15:13）**：三节点 Ready、无 Error Pod、OpenEBS 5 Pod Ready/0 重启、14 PV Bound、IO full avg60 ≤1.24%；k3 一个快照 COW 38.23% → 已扩容 1G→4G（占 9.56%，VG 余 32G）；历史 3 个 `cdc-reconcile-es` Error Job 已被清理（NotFound），当前最新 Job Complete。
- [x] **阶段 2 Gateway API v1.6.1→v1.6.3**：用户 15:13 改裁决批准；备份 21 文件于 k1 `/var/backups/gateway-api-v1.6.1-before-20261231`；官方 bundle SHA256 `356c2b8e…` server-side apply；10 CRD Established、ReferenceGrant storage `v1beta1` 不变、5 Gateway Programmed、对象数未变。
- [x] **promote-release.sh 保留 digest**：改脚本用 buildx imagetools 解析 3 镜像 digest 并写 `tag@sha256`，ci.yml release job 加 TCR login + buildx；已推送 GitLab 与 GitHub main `016c3ce`（含合并 origin PR #3）。
- [x] **阶段 8 边缘网络 newt + Pangolin + gerbil + traefik**：newt 1.22.2→1.23.0 先升全部客户端（node1-7/k1-k3 主机级 + node7 self + k8s Deployment + Mac，逐台握手成功）；Pangolin 1.28.3→1.29.0（sqlite 备份 427M+镜像 641M，migration 1.29.0 成功，healthy，公网 200）；gerbil →1.6.1@digest `03f61662…`；traefik 3.8.0→3.8.3@digest `1b619d8d…`（node7；lyrapass traefik 3.7.12 未动）。备份 `/root/backup-before-edge-upgrade-20261231`。
- [x] **第 7 项（k1:8443 首次拉取入口）**：保留观察、暂不考虑升级/降级；已建 2027-01-07 10:00 一次性提醒复评。
- [x] **迁移后告警修复（17:05–17:18）**：①node3 host-watchdog 清单清掉 12 个已迁边缘容器与已删 Pangolin DB、补 15 个现役容器+newt.service，`retire-check` 清 22 条滞留事件（`docker:crowdsec · node3` 等误报来源），手动/定时 run OK；②OTel 抓取 alertmanager/dragonfly/VL/VT 改静态 Service DNS、移除失效 `prometheus/kafka` 与 elasticsearch-exporter job，`install.sh` 同步，k1 apply otel rev14；③vmalert 下线 ES 规则与 4 条 CDC JMX 规则、更新迁移说明，同步 k1 规则/主机清单后 apply rev30（ConfigMap 16 文件=仓库）；④node3 Alertmanager 配置 repeat_interval 5→15m 并重启、仓库 values URL 同步 30006；删 VM `container_uptime_seconds{host_name="node4"}` 残留序列。验收：VM 4 指标 absent=0、AM 仅 Watchdog、Gatus 40/41（仅 lyrapass-site 预存 404）、`verify-context.sh` 16/16、`harness canary` 21 探针全过。经验见 `context/project/kubernetes/observability/experience/middleware-migration-alert-drift.md`。
- [x] **迁移后监控覆盖恢复（17:44–18:05）**：①node5 部署 `elasticsearch-exporter` 容器（v1.11.0@digest `a056739b…`、host 网络 :9114、凭据 `/opt/es-exporter/es-exporter.env` 0600），node5 `kafka-connect` 重建启用 `jmx_prometheus_javaagent` :9404（配置文件由仓库 `kafka/cdc/connect-metrics-configmap.yaml` 下发、`-p 9404:9404`；顺带补回被迁移收尾删掉的 `/opt/kafka-connect/secrets` 空目录，否则 Connect 重启即 `ConfigException` 崩溃循环；原容器备份 `kafka-connect-bak-jmx-20261231`）；Lighthouse 防火墙 node5 放行 `211.144.221.226/32 → TCP 9114/9404`（`obs-es-exporter-from-k123-20261231` / `obs-connect-jmx-from-k123-20261231`）；②OTel 恢复 `prometheus/kafka`（静态 `kafka-connect-jmx` → 115.159.84.100:9404）与 `elasticsearch-exporter` 静态 job（→ 115.159.84.100:9114），k1 apply rev15；③vmalert 恢复 `middleware-elasticsearch.yml`（4 条）与 `ecommerce-cdc.yml` 4 条 JMX 规则（`CDCConnectTaskNotRunning`/`CDCDebeziumDisconnected`/`CDCDebeziumLagHigh`/`CDCConnectMetricsMissing`），k1 apply rev31（17 文件/19 组/119 条，ConfigMap=仓库）；验收：VM `elasticsearch_cluster_health_status` green=1、`kafka_connect_connector_task_status` 2 条 running、`debezium_metrics_connected=1`、`absent(...)` 全 0；vmalert 仅 Watchdog firing（期间并发会话 CNPG 升级引发 EcommerceHTTPErrorRateHigh 等瞬态告警，非本轮引入）。
- [x] **删除失效 Gatus lyrapass-site 探针（18:52）**：node7 无该站点容器且 16:52 清理 dynamic_config 已移除 lyrapass-site/api 路由 → `lyrapass.apikv.com` 恒 404；从 `components/gatus/endpoints.yaml` 删除该端点（加注释，与 mcm-site 同理），同步 k1 后 `components/gatus/install.sh` 应用，Gatus 40 端点全绿；提交 `b30cdcb1` 并推送 `origin/main`（16 文件，pre-commit 4/4 与 pre-push canary 全过）。
- [ ] **待执行（用户已批准）**：OpenBao 2.7.4（等人工解封窗口）；Argo 事故恢复 5/7→7/7（ApplicationSet 与 application-controller 仍 0/0）；集群 `config-center-web` Deployment 对齐已固定的 digest。
- [ ] **待用户审阅**：57 项清单其余 HOLD/CANDIDATE/BLOCKED 组件升级表单（含破坏性/向上兼容与客户端配置影响），15:13 用户同意可升级、需先看表。
- [ ] **待决策（未裁决）**：OpenEBS 离机加密备份与真实 restore 演练；k3 机械盘 IOPS 根因治理；k1:8443 入口长期形态（观察中，2027-01-07 提醒）；控制面 HA / etcd 专用 SSD（用户 15:13 表示可随时重启，架构变更方案另议）。详见本地审核清单第七节（.project/upgrades/2026-12-31/REVIEW-2026-12-31.md）。
- [ ] **已裁决不做**：destination policy 放宽 / report-only / 方案 B。

## 2026-12-29 · 三节点安全升级与事故恢复（用户已授权）

- [x] Kubernetes 1.37.4、Cilium 1.20.6、containerd 2.3.9 LTS（核心已验收），Helm、crictl、Spegel、Metrics Server、ES Exporter、VPA 共9项。
- [ ] Argo CD 3.6.7 事故恢复及剩余组件安全升级，先恢复调度分布/GitOps，稳定后按 [长期升级总手册](context/team/upgrade-order.md)；Gateway API固定v1.6.3，基础稳定后OpenEBS CSI，OpenBao人工解封。 本地升级目录 .project/upgrades/2026-12-29/ 中的 07-CURRENT-STATUS.md 与 03-EXECUTION-LOG.md 保留实际进度与执行记录。

## 2026-12-27 · k1 IO 预算治理与可观测性安全恢复（方案待评审授权）

- [x] **P0 清盘 + etcd defrag + 迁离两个采集 Deployment（已授权执行）**：删 k1 `/tmp/grafana-13.4.1-docker.tar`(494M) 与 66 个未使用内网 CCR 旧镜像（公共仓库镜像含 Grafana/Alloy/Pyroscope 全部保留），containerd 40G→37G、根分区 57G→54G；etcd 快照 `/root/etcd-snapshot-before-defrag-20261227.db`(68M、SHA256 `b8ad1918…9026`) 后 defrag，DB 70M→53M、空闲 24%→0%、健康提案 7.97ms；`otel-opentelemetry-collector` 与 `vmalert` 加 NotIn k1 后落 k3。etcd WAL fsync p99 62.4ms→14.5ms、控制面 0 新重启，但 `full avg10` 13–19% 仍波动（未稳定 <15%）。
- [x] **P1 k1 专用化调度 + cgroup v2 IO 权重分级（已授权执行）**：11 个留驻工作负载补 `dedicated=control-plane:NoSchedule` toleration 后给 k1 打污点（lyrapass-cloud 新 RS migrate exit 1，撤销其多余 toleration 回原稳定 RS）；3 批迁出 24 个无 PVC Pod，k3 加 `balance=k3:PreferNoSchedule` 防 requests 超 allocatable；部署 k1-io-qos（文件保存在本地 components/k1-io-qos/）（k1 systemd timer 每 2min，54 scope 分档 1000/500/100/30）。k1 Pod 50→26、内存 used 7.3G→5.1–5.4G、`full avg10` 30.89%→0.00–0.14%、etcd WAL fsync p99 62.4ms→9.74ms、控制面 0 新重启、公网入口全 200。
- [x] **P2 第一部分：恢复 Pyroscope + k1 低档 eBPF（已授权执行）**：`sts/pyroscope` 补 dedicated toleration 后 scale=1（沿用 k1 20Gi PVC 保 7 天历史，`/ready` 200）；新增本地清单 components/profiling/manifests/03-alloy-ebpf-k1-low.yaml（独立 ConfigMap 60s/5Hz + `ds/alloy-pyroscope-k1` 仅 k1，k2/k3 维持 30s/9Hz），eBPF tracer 挂载成功、两工作负载 cgroup 权重自动归 30。验收：`LabelValues(node)=k1,k2,k3`、`node="k1"` 火焰图 1304 帧含 Go runtime 栈、etcd WAL fsync p99 5.59ms、k1 `full avg10` 0.24–5.91%、控制面 0 新重启、全集群 0 异常 Pod。
- [x] **P2 闸控部署 + 降档/回滚演练（已授权执行）**：新增 k1-obs-gate（文件保存在本地 components/k1-obs-gate/）（k2 systemd timer 每 1min，最小权限 SA token 经管道传 k2、不入库；dm-0 io_util>0.20 或 etcd p99>0.05 连续 5min 降 120s/3Hz，连续 15min <0.10 且 <0.02s 恢复 60s/5Hz）。演练 `--force-degrade` → Pod 内实测 `120s/3Hz`、`--force-restore` → Pod 内实测 `60s/5Hz`，状态 normal、控制面 0 重启、全集群 0 异常 Pod。本地计划（tasks/2026-12-27-k1-io-budget-observability-restore.md）已转 `done` 并含完成自检。
- [ ] P3 待决策（本计划外独立决策）：是否重启 `2026-12-12-etcd-dedicated-disk-deferred.md` 的 k1 独立 SSD 与 `2026-12-14-control-plane-ha-deferred.md` 的 API 层冗余/stacked-etcd HA（重启条件已满足）。

## 2026-12-26 · Grafana 13.4.1 升级与登录凭据漂移（升级已完成，凭据修复待授权）

- [x] **Grafana 13.2.2 → 13.4.1 升级（chart 15.6.0，revision 14）**：k1 HTTP 临时分发 494M 镜像归档到 k2/k3 并 `ctr images import`（三节点 digest 一致），k1 执行 `components/grafana/install.sh`。验收：Pod 3/3、`/api/health` 内外均 13.4.1、公网 Origin CSRF 双侧正确（允许 401 / 无关 Origin 403）、5+1 数据源与 11 仪表盘预置正常；确认 k1 dm-0 收敛（读盘 300+→~100 MB/s、%util 70.5%、r_await 5.6ms、load 2.3、控制面 45m 无重启）后删除三件升级前备份 `/tmp/grafana.db.before-13.4.1`、`grafana-values-before-13.4.1.yaml`、`grafana-dashboards-before.txt`。镜像归档 `/tmp/grafana-13.4.1-docker.tar`（494M）仍留 k1。
- [x] **Grafana admin 凭据漂移修复（用户单独授权方案 B 真轮换，已完成）**：只读核实漂移仅在 k1 本地降级凭据 `/var/lib/k8s-installer/creds/grafana-admin`（旧随机值 401），真相源 OpenBao `secret/k8s/hosting/grafana` → ESO Secret → Grafana DB 一致（200）。按 DB → OpenBao → ESO（`force-sync`）→ 本地顺序轮换为 48 字符随机 hex（13.4.1 CLI 入口为 `grafana cli admin reset-admin-password`，非独立 `grafana-cli`；首次尝试失败已自动回滚）。验收：新口令/本地文件 `/api/user` 200、旧口令 401，OpenBao/ESO/本地 `cmp` 全一致，`verify-browser.cjs --http-only` 公网 Origin 200 / 无关 Origin 403，ESO `secret synced`、Pod 未滚动。经验见 `context/project/kubernetes/observability/experience/grafana-admin-credential-drift.md`，本地计划见 tasks/2026-12-26-grafana-admin-credential-drift.md。

## 2026-12-24 · CrowdSec 残留 nft 封禁定时对账 + Gatus 监控（已完成）

- [x] **六台客户端对账组件**：`components/crowdsec-reconcile/`（`reconcile.py` + `install.sh` + config + systemd service/timer + README）。主机侧 timer `OnCalendar=*-*-* 0/3:00:00`（每 3h，`RandomizedDelaySec=300`、`Persistent=true`）跑一次，对账 `nft -j list table ip/ip6 crowdsec` 的元素 ↔ LAPI `GET /v1/decisions/stream?startup=true`（gzip + 3 次重试、45s 超时），推 7 条 OTLP gauge 进 VM（`service_name="crowdsec-reconcile"`、`host_name`）。自愈闸门：`--auto-fix` 仅在 `blocked>0 且 edge_in_lapi==0` 时 `nft delete element`（LAPI 里仍有决策须先在 node7 `cscli decisions delete --ip 106.55.46.23`）。验收：6 台 timer `*-*-* 00/3:00:00` 一致、单次运行 `rc=0`、VM `crowdsec_reconcile_ok` 6 条全 1（`lapi_bans=14545`、`blocked=0`、`stale=0`）。
- [x] **Gatus 4 条端点**（`observability-pipeline` 组、6h、1/1 threshold、异常直推 ntfy）：`crowdsec-nft-reconcile`（`min(last_over_time(ok[5h]))==1 and count>=6`）、`crowdsec-edge-not-blocked`（`absent(blocked>0 or edge_in_lapi>0)`）、`crowdsec-autofix-review`（`absent(max_over_time(autofix[6h])>0)`）、`crowdsec-reconcile-heartbeat`（`count(time()-last_over_time(run_ts[10h])<28800)>=6`）。验收：41 条端点全绿、无 failing。**未用 `or vector(0)==0`**（恒非空，12-23 演练教训）。
- [x] **注入演练**：k1 注入 `106.55.46.23` → `ok=0 blocked=1`（同时 `lapi_reachable=0`，因为本机已把到 node7 的 stream 也封了）；service 走 `--auto-fix` → `autofix=1 ok=1 problems=[]`、nft 计数归 0；注入 `203.0.113.254` → `ok=0 stale=1` 不误删。测试残留 series 已从 VM 删（`delete_series` 走 POST）。**踩坑并修掉**：`OnCalendar=*:0/3` 实为每 3 分钟（首版六台跑了 3 分钟一轮）；自愈后强置 `ok=1` 且 `problems` 跨两次采集累积 → 输出 `ok=1` 与「LAPI stream 失败」并存；`autofix_total` 是单次值改名 `_autofix_elements`。
- [x] **经验沉淀**：`context/project/kubernetes/edge/experience/crowdsec-stale-nft-ban-blocks-edge.md` 的「防复发」补 5 类坑 + 组件与端点说明、「证据」补 command/metric 条目；`edge/INDEX.md` 已收录。
- [x] **门禁互斥修复**：决策「tasks/ 用状态头不放复选框」与 kit 的 SELFCHECK（只认 `- [x]`）互斥；按决策意图放宽 `harness/checks/85-selfcheck.sh` 的条目匹配为普通 `- ` 也可，补 `canary/run.sh` 的 `check_selfcheck_item_forms` 回归并修正恒绿的 `positives/SELFCHECK.sh`。验收：`verify-context.sh` 15/15、`harness canary` 21 探针全过。计划见 `tasks/2026-12-24-crowdsec-edge-ban-reconcile.md`。
- [x] **根治 bouncer fail-static（12:40 补）**：6 台 bouncer 改 `nftables.*.set-only: true`（官方支持，只维护 set 内容），`components/crowdsec-reconcile/` 新增 `crowdsec-nft-rules.nft` + `crowdsec-nft-rules.service` 托管 `table ip crowdsec` / `ip6 crowdsec6` 的链与规则，在 `crowdsec-chain-input` / `crowdsec-chain-forward` 的 drop 之前插 `ip saddr 106.55.46.23 counter accept`；`reconcile.py` 新增 `edge_allow_present` 指标与缺失自动重建。踩坑：同 hook 独立高优先级 base chain 的 `accept` 不短路后序 drop、managed 模式 bouncer 退出删整表（切换须先 stop 等退出再 `nft -f`）、set-only 的 set 名无 origin 后缀、named counter 需声明。验收：6 台 `set-only=2/2 allow=1 rc=0`，k1/node3 注入边缘 IP 后 `ok=0 blocked=1` 仍告警但 TCP 443 到边缘保持连通，VM `crowdsec_reconcile_edge_allow_present` 6 条全 1。

## 2026-12-23 · Grafana ops-portal 值班指标缺失补全（已完成）

- [x] **恢复云主机 OTLP 采集**：`opentelemetry/otlp-public-auth` 于 11-25 09:05 轮换后 node1–node6 仍持旧 token，`https://otlp-dev.apikv.com/v1/*` 持续 401，云主机指标自 11-25 09:08 全断（otelcol 进程仍 active）。从集群 Secret 同步新 token 并逐台重启（备份 `.bak-20261223`）；恢复 node1 退役后停用的 otelcol。验收：`host:signal_present` 云主机 4×7 全为 1，`HostMetricsPipelineMissing` 消除。
- [x] **node7 纳入值班主机清单与记录规则**：`hosts/observability/hosts.json` 补 node7(cloud/tencent/disk_alert_owner=vmalert)，`make host-metrics-generate` 重生成 `inventory.generated.json` + `components/vmalert/rules/host-recording.yml`，部署 otelcol-contrib 0.158.0（SHA256 与固定 digest 一致）并 apply 规则到 `vmalert-rules`。验收：`verify-host-metrics.py` PASS 10 台主机×4 信号 + 15 条记录规则 raw/record parity；ops-portal 10 个面板全部返回 10 条 series（网络 20 条）。
- [x] **node1 磁盘告警空档修复**：node1 根分区 91%（34/40G）但 watchdog.timer 随退役停用，`disk_alert_owner` 改 `vmalert`；同步 `test_host_recording.py` 并删除 VM 中旧标签 `host:expected_info` 序列。验收：`make host-metrics-check` 4/4、`verify-context.sh` 15/15、`harness canary` 21 探针全过。经验见 `context/project/kubernetes/observability/experience/otlp-public-token-rotation.md`。

## 2026-12-23 · 修复 GitHub dead-man probe 失败 + CNPG CA 轮换监控与自动同步（已完成）

- [x] **修复 `External dead-man probe` 连续 10 次失败**：12-20 14:09Z 起仅 `config-api.apikv.com/healthz` 返回 503（issue #4），根因是 CNPG `pg-main` CA 于 12-13 自动轮换、旧 CA 12-20 13:13:42Z 过期，而 5 个 Secret 与 Config Center `prod` 环境 10 服务 `bootstrap.yaml` 硬编码旧 CA → `config-center` / `gorse-master` / `virgo-auth` / 10 个 ecommerce 服务 TLS 失败与连锁崩溃。修复：备份 5 Secret → 换为 `pg-main-ca/ca.crt` → 重启直接消费方 → k1 上以 `config-center-operator-prod:token` 跑 `harvest.sh --env prod` 刷新 10 服务并滚动。验收：旧 CA 扫描 0、全部 Pod Running、5 端点预期码、`gh workflow run` 的 run `51218516411` success、issue #4 自动关闭。
- [x] **期一探针与期二自动同步落地**：`components/postgres/manifests/pg-ca-watch/`（probe.py、autosync.py、RBAC、`0 */23 * * *` 探针 + `10 */23 * * *` 自动同步，22h 门闩保证实际 23h 全量比对）与 `tools/pg-ca-sync.sh`。探针读 CNPG 权威到期与 15 处消费方指纹，推 4 条指标到 VM；期二四闸门（漂移、连续 2 轮跨度 ≥20h、**新 CA 剩余 > 20 天**、CNPG 健康），带内存备份与失败回滚。验收：手动探针 `drift_count: 0, remaining_days: 80.5`；`pg-ca-autosync-manual` `skip: no drift`；22h 门闩恢复 79200。
- [x] **Gatus 统一面板与告警**：`components/gatus/endpoints.yaml` 的 `observability-pipeline` 组新增 4 条直查 VM 的自定义 HTTP 端点（`pg-main-ca-expiry/drift/probe/autosync`，阈值写进 PromQL，6h 间隔、1/1 threshold），由 Gatus `custom alerting` 直推 ntfy；撤回 vmalert 重叠 6 条 `PGMainCA*` 规则避免双发。验收：4 条新端点全绿、vmalert `PGMainCA*` 为 0。
- [x] **端到端故障注入演练（旧 CA / 正确 CA / 自动同步 / 20 天闸门 / 业务侧）**：实测探针 `drift_count=1` → Gatus TRIGGERED、恢复 CA → RESOLVED、期二自动修复、闸门 `gate-blocked` 不写资源、`virgo-auth` 复现 `x509: certificate signed by unknown authority` 并随 CA 恢复。演练暴露并修复 2 个模式性 bug：① `replace_first_cert` 在首块已正确时误覆盖 redis CA，改为严格只处理首块；② Gatus `absent(max_over_time(...))` 取代恒绿的 `(max_over_time(...) or vector(0)) == 0`。演练样本已清理、全绿。完整实现与证据见 `PG-CA-ROTATION-REMEDIATION-PLAN-2026-12-23.html`，经验沉淀见 `context/project/kubernetes/postgres/experience/cnpg-ca-rotation-stale-ca.md`。
- [ ] 待确认：Gatus 直推 ntfy 的 TRIGGERED/RESOLVED 已由 Gatus 日志确认发出，但 ntfy 主题禁止 publisher token 读历史，客户端实际到达待用户在 ntfy App 确认。

## 2026-12-14 · 控制面早期预警（P3 已完成）+ P2 HA 评估（待决策）

- [x] P3 早期预警规则上线：`components/vmalert/rules/control-plane-early-warning.yml` 新增 5 条（节点内存已用 >0.90/5m、kube-system 容器 15m 内重启增长/3m、apiserver 5xx 比例 >2%/5m、apiserver 504 比例 >1%/5m、etcd WAL fsync p99 >100ms/5m）。用户给的 `node_memory_MemAvailable_*` / `kube_pod_container_status_restarts_total` 在本集群不存在，已实测翻译成 OTel 口径 `host:memory_used_ratio` / `k8s_container_restarts`；5 条表达式先经 VM 实时查询验证语法与基线静默，再由 ConfigMap + vmalert 滚动重启生效。验收：`/api/v1/rules` 见 `control-plane-early-warning` 组 5/5 inactive、全局仅 Watchdog firing。备份 `/tmp/vmalert-rules-backup-20261214.yaml`。
- [x] P2 控制面 HA 成本收益评估：`context/decisions/proposed/2026-12-14-control-plane-ha-deferred.md`（含实测现状：单 etcd 成员、无 API VIP、三节点同机械盘、k3 内核 7.0.0-38、41h 内 KCM/scheduler 各重启 100+；结论：先做 API 层冗余 + k3 内核升级 + etcd 快照，完整 stacked-etcd 三节点作为独立项目择窗口）。决策索引已同步。
- [ ] P2 待决策：是否先实施「API 层冗余」（k2 加 apiserver 静态 Pod + VIP/LB，不碰 etcd quorum），以及是否重启 `2026-12-12-etcd-dedicated-disk-deferred.md` 的 SSD 评估。

## 2026-12-12 · 边缘主入口 node3 → node7 迁移 + 版本升级（已完成，含遗留项）

- [x] 备份：node3 全量 477M 一致性快照（`sqlite3.backup()`，integrity ok/150 表），node3 本地 + 本机备份目录（.workbuddy/backup/edge-migration-node3-20261212，已 gitignore）。
- [x] 客户端先行：9 套 newt（node2/3/4/5/6 + k1/k2/k3 主机级 + k8s Deployment）全升 1.22.2，`Server version` 与握手确认；再升服务端 Pangolin 1.28.3（先客户端后服务端铁律）。
- [x] node7 建栈：pangolin 1.28.3 + gerbil + traefik 3.8.0 + crowdsec + SafeLine 六容器 + 两静态站，共 12 容器；schema 自动迁移 1.27.1→1.28.0→1.28.2；WAF 插件（vendored Badger/CrowdSec/SafeLine）实测拦截生效。
- [x] DNS 经 tccli 切换：`*.apikv.com` 泛解析 + `@` 裸域 A 记录 → 106.55.46.23（原 193.112.22.183）。各主机 `resolvectl flush-caches` + newt 重连，nodecluster/k1-3/node2-6/site15 共 9 站点 online。
- [x] node3 旧入口 12 容器 stop（未删，回滚用）；`pangolin-strict-route.timer` stop+disable；业务后端容器（casdoor/postgres/ntfy/webhook/licensed/blog 等）保留。停 node3 后业务域名全 200/302、WAF 仍生效，node7 独立承接已验证。
- [x] 排障复盘（三叠加根因，已沉淀记忆）：① node7 云防火墙（Lighthouse）未放行 UDP 51820/21820 → WG 数据面丢包、502（`nc -u` 假成功，判据是 `tcpdump` 见包）；② gerbil `:latest` 直拉漂到错 digest，已从 node3 save/load 对齐；③ node2 遗留 17 天前的 `/tmp/newt-1.20.1` 孤儿进程抢同一 site，已清。**教训：迁入口须云防火墙 + ufw 两层放行，:latest 镜像从源机 save/load。**
- [x] **证书续期链条迁 node7（12-12）**：acme.sh 全目录（含 DNSPod DNS-01 凭据）整体迁到 node7；renew/distribute 两脚本落地，distribute 删除 node7 不存在的 blog 目标、只留 pangolin 证书；systemd `apikv-cert-renew.timer` 启用（下次触发 12-13 03:47 CST）；ntfy 通知链路同步（HOST_LABEL=node7、notifications.json host=node7，避开 host 字段陷阱）。验证：`--test-notify` sent=2/failed=0；端到端 dry-run acme 正确 skip（下次续期 2027-01-22）、指纹一致未触发 distribute、traefik 未重启、生产证书零改动；node7 本地 443 指纹与预期一致、业务域名全 200、WAF 仍拦截。node3 旧 timer stop+disable，unit/脚本保留回滚。备份在 node3 `/root/edge-migration-backup-20261212-115419/cert-chain/`（9 文件含 SHA256）。
- [x] mac 开发站点 newt（siteId 21）切换后自愈（12-12 核实）：13:33 已重连 Pangolin 1.28.3 并建立隧道，面板 online=True；LaunchAgent `com.fosrl.newt` 为 `keepalive|runatload`、PID running，重启可自动拉起，无需修复。仅 siteId 19（Windows）为长期预期离线。
- [x] **证书续期 force 闭环演练（12-14，把"最没把握"变已验证）**：node7 `/usr/local/sbin/apikv-cert-renew --force` 真实向 ZeroSSL 签发新证书（到期 2027-02-04→2027-03-14，ARI 下次续期 2027-03-01），acme→stage→distribute→原子落盘→重启 traefik→s_client 指纹回读→写 deployed-fingerprint 全链路成功（RENEW_EXIT=0，fingerprint B6FC…FDA6）；业务 6 域名全 200、WAF 403。演练前独立备份 node7 `/root/cert-force-drill-backup-20261214T024153Z` + 本机备份目录（.workbuddy/backup/cert-force-drill-pre-20261214）。**附带发现并自愈**：演练前 WAF 曾 fail-open（`.git/config` 200 + detector `T1K invalid tag`），经逐文件比对确认非迁移引入（插件 37 源码 SHA256/镜像 digest/PoolSize=8 均与 node3 一致），系 detector 长运行连接劣化，traefik 重启后恢复 403。
- [x] **回滚资产清理（12-14，node7 测试通过后执行）**：删除 node3 的 12 个 Exited 旧入口容器 + 2 个旧 timer（apikv-cert-renew / pangolin-strict-route 的 service+timer unit 文件），全部已 stop/disabled 状态；元数据/unit 备份在 node3 `/root/node3-rollback-cleanup-backup-20261214/`（16 文件）；业务后端容器（blog/casdoor/postgres/ntfy/licensed 等）保留。清理后 node7 独立承接、6 域名全 200、WAF 403、12 容器全 up，完全迁移终验通过。920M 镜像 tar（node3 `/root/edge-images-transfer.tar`）已删除（本机 /tmp 副本已被系统清理），477M 迁移配置备份保留。
- [ ] 回滚路径（已失效，仅留档）：DNS A 记录改回 193.112.22.183；node3 旧容器/旧 timer 已于 12-14 删除，需从镜像重新创建 + 从 `/root/node3-rollback-cleanup-backup-20261214/` 恢复 unit；node7 侧配置/db 快照、证书演练前备份保留。
- [x] **casdoor 故障修复 + 保留 node3（12-14，用户决策"修，保留在 node3"）**：casdoor 自 11-25 起崩溃重启 4476 次、`casdoor.apikv.com` 502，根因是 node3 PG `server.crt`（`CN=*.apikv.com`，零游离于续期链外的自管证书）11-25 过期，`sslmode=verify-full` 校验失败启动即 panic。修复：把 node7 的新 fullchain（B6FC…FDA6，到期 2027-03-14，同为 ZeroSSL ECC CA2/3 证书链/SAN `*.apikv.com`，与旧证书同构）流式同步到 node3 `/home/docker/postgres/tls/{server.crt,server.key}`，保持 owner 999:999 / mode 644:600（容器内 postgres uid=999），重启 PG + casdoor → `/api/health` 200、restart=0、healthy。**纳入续期链根治**：node7 生成专用 ed25519 密钥（`/root/.ssh/id_ed25519_pgcert`，node3 authorized_keys 用 `from="106.55.46.23"` 限定）→ `/usr/local/sbin/apikv-pg-cert-sync`（node7 推）+ `/usr/local/sbin/apikv-pg-cert-apply`（node3 校验 fullchain=3/ZeroSSL/SAN/公钥匹配/链校验 + 幂等指纹判据 + 备份回滚 + cat 保 inode + 重启 PG/casdoor + s_client 验 52288）；挂进 `apikv-cert-distribute` 末尾（`trap - ERR`，失败只告警不回滚 node7 主链路）。幂等路径实测 SKIP 无副作用；node7 与 node3 证书指纹一致。node3 `certificate-notify.py` 的 CERTIFICATE 从僵尸 stage 路径改指 PG 证书（备份 `.bak-before-pgcert-20261214`）。修复前备份 node3 `/root/pg-cert-fix-backup-20261214`。
- [x] **casdoor/PG 证书监控补强（12-14，用户选方案 A：Gatus 外部探测）**：Gatus（集群 ops/gatus，v5.36.0）ConfigMap `gatus-config` 的 `endpoints.yaml` 已有 `public-edge_casdoor` 探针（探 `/api/health`），本次三处改动：①修正过时注释（原误写"node1 本地站点"，实为 node3→newt site15→node7 隧道暴露、11-25~12-14 崩 4476 次）；②给其加 `[BODY].status == ok`（防反代 200 假活）；③新增独立探针 `casdoor-pg-cert-expiry`（6h 间隔、阈值 `[CERTIFICATE_EXPIRATION] > 720h` 提前 30 天预警）。**关键事实**：casdoor 公网证书 = node7 边缘证书 = node3 PG `server.crt` 同一张（指纹 B6FC…FDA6、到期 2027-03-14 已三处核对），故探 casdoor 域名证书即探 PG 证书；当前剩余 2180h(90.8d)，阈值 720h 健康不触发、临期会提前告警。apply 后 `rollout restart deployment/gatus` 加载；验证 33 探针全健康、2 条 casdoor 断言全 True、业务 7 域名全 200 + WAF 403。备份：本机备份文件（.workbuddy/backup/gatus-config-before-casdoor-monitor-20261214.yaml） + 集群 `cm/gatus-config-backup-casdoor-20261214`。方案 B（node3 本地 timer）未采纳。
- [x] **Gatus 两个既有小问题修复（12-14，用户授权"补上对应的"）**：①补容器 cpu limit——deploy/gatus 原有 `requests.cpu=25m` + `limits.memory=192Mi` 独缺 cpu limit（rollout 报 `Policy require-requests-limits failed`），patch 加 `limits.cpu=200m`（8x request，宽松避免 Go GC/启动尖峰 throttle），滚动后新 Pod `limits: cpu 200m/192Mi`、33 探针全健康，备份本机备份文件（.workbuddy/backup/gatus-deploy-before-cpu-limit-20261214.yaml）。②修 `gatus.apikv.com/` 根 404——根因是 Pangolin 侧从未建 gatus 资源（DNS 正常指向 node7，但 `matched: []`，Gatus 集群内走 `status.dev.test` HTTPRoute），经用户选"公网暴露+SSO保护"：用 Pangolin 管理 API（`/api/v1/auth/login` + `X-CSRF-Token: x-csrf-protection`，脚本先例在相邻 docker-deploy 仓 `pangolin/reconcile-k8s-dev-resources.sh`）建 `resourceId=95` gatus.apikv.com、`sso=true`（自动 policy 84）、`tlsServerName`/`setHostHeader=status.dev.test`（关键：集群 HTTPRoute hostname 只认这个，实测 gatus.apikv.com/gatus.dev.test 打 Gateway 均 404）、target siteId=11→10.10.31.240:443 method=https。验证：匿名根路径 404→**401**（SSO 在拦）；临时关 SSO 后公网根路径 **200**+完整 dashboard、status API 200，证明底层链路正确，随即恢复 SSO（匿名 401，终态 sso=1/enabled=1）。备份：Pangolin db 容器内 `/app/config/db/db.sqlite.bak-before-gatus-20261214`（427M，quick_check=ok，基线 gatus=0）。⚠️ 注意 Gatus web 本身无鉴权，公网安全完全依赖 Pangolin SSO，**不要误关 resource 95 的 sso**。

## 2026-12-14 · node7 补装 self-newt（服务端 + 客户端双角色）

- [x] **面板缺 node7 站点根因与补装**：RUNBOOK §2 原写"node7 做主机级 newt 客户端"只是 12-12 计划，
      迁移实际只升级既有 9 套客户端、从未为 node7 本身建站（DB 12 站点无 node7，主机无 `/usr/local/bin/newt`、
      `/home/docker/newt/newt.env`、`newt.service`、newt 进程），截图即真实状态。**用户决策"补装 self-newt"后**：
      先 `sqlite3.backup()` 快照 node7 Pangolin DB 到 `/home/docker/pangolin/config/db/backups/db_before-self-newt-20261214T050212Z.sqlite`
      + 原 12 站点清单到 `/root/self-newt-sites-before-20261214T050212Z.txt`；`newt-host.sh` 默认版本 1.21.0→1.22.2
      （保留 `NEWT_VERSION` 覆盖），执行 `NEWT_VERSION=1.22.2 ./newt-host.sh add node7`，建站 `siteId=22`、
      1.22.2 主机级 newt 通过 ghfast.top 下载、systemd 开机自启，自连本机公网 `pangolin.apikv.com`（HTTPS hairpin 200）。
      验证：`Newt version 1.22.2` + `Server version: 1.28.3` + `Tunnel connection established` + 面板 `node7 siteId=22 online=True`。
      `add` 首跑因 6s 内心跳未刷新误报"面板未 online"（站点随后即 online），脚本已改为重试等待 30s。
      当前 0 个 target 指向 siteId 22，仅补齐站点形态、不改业务路由；UDP 51820/21820 由 gerbil 占用、newt 出站用临时端口不冲突。
      真相源同步：`context/team/topology.md`（siteId 22 + 13 站点/12 online）、`NODE7-SECURITY-HARDENING-RUNBOOK.md` §2/§3.3、
      `components/newt/README.md` §5.1 当前值注记、`.workbuddy/memory/MEMORY.md`。

## 2026-12-12 · d.apikv.com 总控制台退役（完全清理）

- [x] 页面本体：集群 `sites` 命名空间删除 `deploy/homepage`(2副本)、`svc/homepage`、`secret/homepage-secret`、两条 `d.apikv.com` HTTPRoute；Pangolin 删除资源 `d-console`(rid 74, SSO 墙)及其 target 99（DB 先 `backup()` 一致性快照至 `db.sqlite.bak-before-dconsole-delete-20261212-093656`，`foreign_keys=ON` 级联，policy 74 属另一资源 `palserver pdapi` 未动）。
- [x] 可观测：Gatus 删除 `public-edge/d-console-edge` 与整个 `console-edge` 分组（11 条零告警卡片探针，组注释本就写明只服务该控制台），`endpoints.yaml` 397→310 行；k1 同步后重跑 `components/gatus/install.sh`，集群 ConfigMap 310 行、0 处 d 引用，Deployment 随指纹滚动。
- [x] 仓库：homepage 组件目录（原 components/homepage/）已删除（`git rm`，5 文件），`_lib/env.sh` 白名单移出 `HOMEPAGE_IMAGE`；vmauth/vmalert 文档去掉 d 控制台使用方/契约方，注明退役。
- [x] 保留项（避免误删）：node3 compose `homepage` 容器是主站 `apikv.com`（Gatus `node1-public/homepage` 探针目标），host-watchdog `node3.env` 的 WATCH `homepage` 同指该主站；vmauth read-token 仍被 `metrics-edge` 探针与 control-tower 使用，不轮换。
- [ ] 回滚说明：Pangolin 侧可从上述 DB 快照恢复 rid 74；页面回滚需从 git 历史恢复已删除的 homepage 组件目录（原 components/homepage/）+ 重建集群对象 + Pangolin 资源指向 siteId 11 网关（target 10.10.31.240:443 / internalPort 50191）。

## 统一主机资源契约

- [x] 现役采集代码迁入 `hosts/observability`，以同一主机清单生成云主机 inventory 和预期主机 recording rule；五台云主机通过新入口验证，均 `changed=0`。
- [x] 新增共享 CPU 忙碌、iowait、内存、磁盘、网络、原始心跳与逐类覆盖规则；隔离引擎验证多核/重复来源/缺整核/单信号缺失/整组中断，现网 8 台同一评估时刻 raw parity 通过。
- [x] Grafana 与 d 总控制台改用共享记录；缺失、旧缓存和请求失败不呈现为正常零值。
- [x] control-tower 0.2.21 经 CI/GitOps 上线；真实登录系统页通过全部主机、独立iowait与新鲜度检查。三仓已提交推送，Kubernetes功能分支已快进main。完整E2E仍有原有legacy-token窗口1项失败，未修改审计门禁。执行记录见 `tasks/host-metrics-unification.md`。

## 安全：历史凭据清理

- [ ] 本次审查发现旧示例仍含内嵌私钥和疑似令牌。两份独立 `tls.key` 已停止 Git 跟踪并保留本地副本；还需私下核实其余命中、轮换仍有效的凭据、清理示例，并评估历史重写。增量扫描通过不代表整个仓库可公开；完成处置前不要把完整历史推送到新的公开远端。

## 2026-09-24 · Silo 对象存储恢复部署

- [x] 恢复 `components/minio/` 作为 Silo 单实例部署器：镜像固定 `pgsty/silo:RELEASE.2026-09-16T00-00-00Z`，OpenEBS LVM RWO PVC，`Recreate` 更新策略。
- [x] 对外入口固定为 S3 API `silo-api.apikv.com` 与 Web UI `silo.apikv.com`；Pangolin 两个 resource 均绑定 `k8s-cluster` site，公网健康检查与签名 S3 读写闭环已通过。
- [x] root 凭据写入 OpenBao `secret/k8s/hosting/minio`，由 ESO 物化 `minio/minio-root`；Scorpius 本地管理凭据只写 gitignored `.silo-admin.env`，不进入仓库或日志。
- [ ] 单实例、单盘无节点级冗余；重要对象的异地备份与恢复演练仍需另行实施。

> 本次部署取代 2026-08-20「迁 SeaweedFS、保持 `ADDON_MINIO=false`」的旧决策。下方历史记录保留原文，不再代表当前运行状态。

## 2026-09-11 · Config Center 自动填充 + 凭据真相源迁 OpenBao + Reloader

- [x] **service token 自动轮换 CronJob 已启用**(09-15):镜像走 TCR(`kubernetes-tools@sha256:14859b5e…`,基础镜像 alpine 3.20 amd64 经 node1 镜像进 TCR——Docker Hub/GHCR 集群和本机都不通),最小 RBAC(按名字 get/patch/watch,无 list/delete),每周日 03:17 轮换 pre 10 个 service token。**两次集群内演练**:`drill-1534` 失败并暴露真缺陷——脚本先吊销旧 token 再滚动消费者,滚动在第一个 Deployment 因缺 `list` 超时退出,9 个服务的 Pod 拿着已吊销 token 跑(watch 401);且"读回验证"用的是 operator 头没验新 token。手工滚动止血后重写为三阶段(A 签发+新 token 读回+写 Secret → B 滚动等就绪(只用 get 轮询) → C 才吊销;旧 id 落 previous 注解,失败重跑进续跑模式);`drill-1542` 全绿,独立核验旧 token revokedAt、10 服务 0 个 401。operator 自身轮换仍需管理员授权,不自动化
- [x] **Web operator role 浏览器级 E2E 跑通 + 顺带抓到 legacy token 命中源**(09-15):control-tower 真环境 Playwright 15/16 绿,含 `/tokens` 签发→WatchKeys 长流→吊销后拒绝读取。唯一红的是 `machine_token_legacy_hits=12`——12 次全是 09-12 我在 Mac 上跑 cart `make dev` 打的:本地 gitignored `source.dev.yaml` 里塞的是 legacy 共享 token,因为 Config Center 的 dev service token 是 8-31 旧内网集群签的(老命名 `cart-service`/`search-product`/`user-identity`,明文已丢)且集群没有 `ecommerce-config-source-dev`。修法:harvest 补「selector 里没它就签」(原先配置无差异会跳过,新环境永远建不出 selector),`ENV=dev harvest` 建 selector + 10 枚 dev token,Mac 本地文件切到 `ct_` token(`make dev` 复跑 legacy 命中 12→12 不增),8-31 那 10 枚孤儿已吊销。**处理那条红的(09-15)**:① 重启 config-center 归零当前值(量表从进程启动累计,不重启永不归零——这是让它有归零之日的必要动作,不是作弊);② 7d 窗口看的是样本不是命中:旧进程一直上报 12 到 07:50Z 死掉,所以 `max_over_time[7d]` 要到 **09-22 07:50Z** 才归零,比文档预想的 09-19 晚;③ 不删 VM 历史(那是篡改审计)。**真正的解决是关掉 legacy 分支**:集群全部 Secret 核对无任何消费者再持有共享 token,control-tower 分支 `chore/retire-legacy-shared-token`(3bc06e5)已删 `CONFIG_CENTER_SERVICE_TOKEN` 环境变量/Secret 引用/`MachineScope.Legacy`/量表/e2e 零命中用例,Go 全绿;按规则最后一次命中 + 7d = **09-19 03:55Z 后合并发版**。顺手修了 main 上过时的 `TestConfigImagesUseGHCR`→TCR(094ba3d);**注意**:TCR 仓库私有(匿名 401),而 058a97e 换了 TCR 镜像却没加 imagePullSecrets、另一条测试还断言不得引用 tcr-pull——这是你迁移中的事,未动
- [x] **harvest 缺陷锁死**(09-15):决策抽成纯函数 `service_action()`(skip/token-only/write),`tests/harvest_decision_test.py` 7 例并挂进 `mapping_test.sh`(旧逻辑跑它确实红);token-only 不再 put_key(内容没变不该涨 revision,读回改比库里原文);稳态实测 cart/dev v8→v8 不涨
- [ ] Consul ACL 全新集群重建演练（延期：恢复脚本已在现有集群幂等验证；留待维护窗口）
- [ ] OpenBao 集群外备份（延期：Velero/外部 OpenBao 副本，留待灾备窗口）
- [ ] 告警与基础设施观测剩余缺口：观察并校准 bridge 20/h 试运行预算、确认手机主题订阅、建立独立外部 dead-man、查明 Vector 安全指标缺失；补齐宿主 watchdog/资源、容器实际用量和服务专属指标。CNPG 备份/PITR 与 Backup/ScheduledBackup 对象状态采集另行实施。问题工作台及实例/对象证据使用方法见 `components/grafana/README.md`；实时状态按接口与浏览器现查，不以本待办替代运行验收。
- [x] Consul ACL 恢复自动化(09-12):`components/consul/install.sh` 幂等补 policy `ecommerce-services`；应用 token 有效则保留，缺失/失效才重签并更新 `ecommerce/consul-ecommerce-token`；机房集群实测重复安装成功，token 未变化；`ACL not found` 根因是原 Secret token 已被 Consul 服务端清除，已恢复

> 起因:每次集群重建都要人肉重取各组件地址/凭据写进 Config Center 十份 `bootstrap.yaml`(09-06 为此写了 `config-center-pre-seed.sh`,09-11 又补两次)。定稿:**声明优先、发现校验**——组件在 `component.env` 声明契约(`PROVIDES/SVC/PORT/SCHEME/CRED_SECRET/CA_REF/VAULT_PATH`),集群外实例在 `components/_external/*` 同形声明;凭据真相源 OpenBao(`ESO_STORE`),路径按集群分 `k8s/<CLUSTER_NAME>/…`;地址策略 pre→Svc DNS、dev→`.dev.test`+CA,放弃「优先 HTTPRoute」。全套手顺:`tools/config-center/README.md`。

- [x] P0 契约字段 + `CLUSTER_NAME`/`CC_PROVIDERS`/`ESO_STORE` + `_external/{postgres,redis,otlp,elasticsearch}-node3`、`casdoor` + `tools/verify-contracts.sh`(80 阶段 `contract` 步;机房集群六项全绿)
- [x] P2 `tools/config-center/mapping.yaml` + `harvest.py`(schema `$defs` 推导要填哪些块、只改映射路径、往返等价自检、jsonschema 校验、脱敏 diff)+ `tests/mapping_test.sh` 门禁;机房集群 dry-run:10 服务唯一差异是 `postgres.host` IP→`pg.apikv.com`(契约声明的域名,集群内已核对可解析)
- [x] P1 dragonflydb/grafana/bugsink/healthchecks 改 `externalsecret.yaml`(`cred_via_eso`:ESO 优先、store 未就绪或 `OFFLINE=1` 降级 get_cred、值变则显式 rollout);`tools/openbao-seed.sh`(集群内取现值、外部依赖从 Config Center 现值反向抽取);cert-manager 根 CA `PushSecret`(eso-push 只写 `ca/*`);**机房集群已播种 8 条路径并把 dragonfly Secret 切到 ESO(值未变、Pod 未重启)**
- [x] P3 `mapping.yaml consumers.config-center`:同一映射喂 config 服务自举 Secret(redis←redis-node3、otlp←集群内 collector);dry-run 与现值**零差异**(契约链能逐字重现手写配置)
- [x] Reloader 组件 `components/reloader/`(`ADDON_RELOADER` 默认关;只滚带注解的工作负载;dragonflydb install 已打点名注解);描述文档在 ecommerce `docs/reports/2026-09-11-reloader-reference.md`,博客「基础设施篇:Reloader 让 Secret 变更自动滚动 Pod」
- [x] **P4 control-tower operator machine token 已发版**:control-tower `babd5e8` + tag `0.2.11`(CI 全绿),机房 config 服务 09-12 01:12 滚到 0.2.11,`goose: successfully migrated database to version: 3`,healthz 200(集群内/公网)。operator 只限自身 environment、不能签/吊 operator、不能 DeleteKey/Rollback
- [x] **签 operator token**:09-12 09:42 `tools/config-center-operator-token.sh` 签发 id `2005f656…`(environment=pre, namespaces=*),存 Secret `config-center/config-center-operator`,读键/列 token 自检通过;`/root/.casdoor-login` 已 shred
- [x] **Mac 开发机经 Pangolin 的 `pangolin` 策略 + `make dev` 跑通**(09-12):Mac 不在机房 LAN、`10.10.31.x` 不可达,split DNS 只解决解析。改走现有 Pangolin:云防火墙开 30005、VPS gerbil/Traefik 加 `tcp-30005`(重建约 10 秒中断,已验证恢复)、API 建资源 `consul-dev`(HTTP,SSO 关,tlsServerName/Host=consul.dev.test → .240:443)与 `redis-dev`(raw TCP 30005 → .243:6380 直通);Dragonfly 证书 SAN 加 `redis-dev.apikv.com`(`${REMOTE_HOST}`),install.sh 证书变了也滚动。契约新增 `REMOTE_HOST/PORT/SCHEME/CA`,harvest 新增 `--strategy pre|gateway|pangolin`(dev 默认 pangolin)。dev 环境重写(v6/v7);Mac 上 `cart make dev`:Config Center → PG → **Redis `redis-dev.apikv.com` 连接成功** → 30006 起、healthz 200。Consul 走 `consul-dev.apikv.com` curl 200(make dev 的 CONSUL_ENABLED=false 不注册)。Pangolin 凭据文件与 cookie 用后即删
- [x] **dev 策略真集群实测 + dev 环境已重写**(09-12):`ENVIRONMENT=dev` 签 operator(id `856b338c…`,Secret `config-center-operator-dev`),`ENV=dev harvest --no-restart` 重写 10 份 dev bootstrap(各 9 处:redis→`redis.dev.test:6380`、consul→`consul.dev.test:443` https+CA、PG IP→域名;v4/v5→v5/v6),原来存的是已消亡内网集群的值。消费方闭环:用 dev selector 的 service token 读回 cart/dev v6,按其中的值从 node4 宿主机(LAN)真连——Redis TLS+AUTH `+OK`/`PING +PONG`,Consul 经网关 `200`。**发现**:Mac 不在机房 LAN,VIP 不可达,dev 策略服务的是 LAN 开发机;`.dev.test` 解析要逐条写 /etc/hosts 或 split DNS(**/etc/hosts 不支持通配**)。**踩坑**:operator-token 脚本第二个环境覆盖了同名 Secret 里 pre 的明文——已改为非 pre 环境带 `-<env>` 后缀,pre 重签为 `1f6b0baf…`,被覆盖的 `2005f656…` 已吊销
- [x] **从零合成 + 装完就填好**(09-12):`tools/config-center/templates/` 10 份脱敏骨架(映射路径与非空机密为 `__HARVEST__`,现网为空的支付/gorse key 保持空),键不存在时 harvest 用骨架合成整份→契约填满→schema 校验→拒绝残留占位符(pre 下假 namespace dry-run 34 处全填、schema 通过);`CC_AUTO_HARVEST=true` 让 80 阶段末尾自动 harvest(节点上隔离验证两种取值)。`config-center-pre-seed.sh` 的「从 dev 复制」不再是新环境前置。**约束**:operator 按 environment 收窄,新环境要先 `ENVIRONMENT=<env> config-center-operator-token.sh`
- [x] **正式写入 + dragonfly 轮换已完成**(09-12):harvest 写 10 份 bootstrap.yaml(唯一改动 `postgres.host` IP→`pg.apikv.com`,v3/v4)并滚动全绿;`rotate-credential.sh dragonfly` 09:46:30→09:49:10 四段跑通:OpenBao 新值 → ESO 物化 + dragonfly 滚动(顺带 chart v1.40.1→v1.40.2,resolve_version 取了最新) → 10 份 bootstrap 再写一版(v4/v5) → 11 个 Deployment 就绪;三方哈希一致(OpenBao = Secret = Config Center `e41768a33f62`),cart 日志零 AUTH 错误。**旧密码(`376a2edb4a28`)至此作废,含历史上漏进 git 的那份**
- [ ] ecommerce 仓 `backend/services/*/configs/pre.yml` 本地工作副本含 Dragonfly 旧密码(已 gitignore, 但历史上漏进过 git —— 其 `.gitignore` 注释记的 4a3eb70b):轮换是唯一彻底的处置。09-11 顺手把 20 份每服务 `.gitignore` 合并成 `backend/.gitignore` 一份
- [x] `ClusterSecretStore vault`(VPS)死接线 09-11 删除;`components/external-secrets/install.sh` 改为「有 AppRole 凭据才建」,README/README.md/config.env 注释改为 OpenBao 定稿;ecommerce TECH.md/STACK.md/DEVOPS.md 回填,TECH-RADAR §4.9 加复审附记
- [ ] OpenBao 成为正式凭据后端 ⇒ 触发 ecommerce TECH-RADAR 10.3 Velero 条款③(其 file 存储里是真凭据);在那之前重装后靠 `openbao-seed.sh` 从现网反向重建
- [ ] harvest 自动触发(CronJob 或 ESO 事件)落地后再把 `ADDON_RELOADER` 打开,否则只会把「密码不一致」从提供方挪到消费方(reloader README §1)

## 2026-09-04 · Meilisearch 运行时退役

- [x] ecommerce 搜索链已切到 Elasticsearch，回滚窗口结束后卸载 `search/meilisearch` Helm release。
- [x] 删除 StatefulSet、Service、ServiceAccount、ConfigMap、master-key Secret、两条 HTTPRoute、10 GiB PVC/PV 与 `search` namespace；全集群工作负载、历史 Job 与 NetworkPolicy 不再引用 `7700`。
- [x] 保留 `components/meilisearch/` 作为显式人工回滚安装器，但 `ADDON_MEILISEARCH` 和 `DEFAULT_ENABLED` 均改为 `false`，默认重装不得重建该组件。
- [x] 旧安装状态不得复活组件：`install.sh` 对旧 `components.selected` fail-closed（仅 `config.env` 显式 `ADDON_MEILISEARCH=true` + 重置阶段，或单独执行时 `MEILISEARCH_RETIREMENT_ROLLBACK=true` 才放行）；`--reset-state 80-components` 现在连带删除 `components.selected`；node101 的残留选择已手工删除。

## 2026-08-21 · 与代码对账 + 重装准备(组件数据不保留)

> 本文件自 08-18 后停更,期间仓库完成整形重构与四天组件工作;本段先补账,再为即将执行的集群重装固定「什么会自动重建、什么需要手动」。下方 08-06/08-17 各段引用的旧目录(`kafka/strimzi-kafka/`、`jaeger/`、`minio/yaml/`、`loki/helm/`、`victoriametrics/single/`、`opentelemetry/server/helm/`)已不存在——或按组件契约重写为 `components/<组件>/`,或删除;`archive/` 冻结的是历史清单(原 cloud-native-deploy 资产与本仓旧存档),不再部署。

### 补账:08-17 重构 → 08-20(按提交序)

| 日期 | 内容 |
|---|---|
| 08-17 | **仓库定形**:原 `kubernetes`(安装器)与 `cloud-native-deploy`(组件资产)合并为「安装器 + 组件库」单仓——`bootstrap/`(11 阶段:预检→系统→内核→下载→运行时→etcd 盘→kubeadm→Cilium→存储→组件→验收;`config.env` 唯一配置入口;断点续跑/离线包/`--reset-cluster`)+ `components/`(一目录一组件,统一契约 component.env/install.sh/values.yaml/README/examples;`80-components.sh` 只做扫描→选择(依赖补选)→拓扑分层并行)+ `infra/` + `archive/`。metrics-server、cert-manager/gateway、观测五件、数据面七件先后迁入契约 |
| 08-18 | 对外域名后缀 `app.com`→`dev.test`(RFC 6761 保留域,公网永不解析);泛域名证书重签 CN/SAN,17 条 HTTPRoute 已 patch;archive 与 legacy 不改 |
| 08-19 | postgres 组件:CNPG 算子 + 实例经网关 TLS passthrough 直连打通、`Database` CR 声明式建库;新增 redis/tempo/seata/vpa/okteto/newt 六组件并登记 config.env 开关 |
| 08-20 | **选型定稿栈 12 组件按契约落地**(nats/victoria-logs/vector/clickhouse/openfga/openbao/trust-manager/kyverno/keda/argo-rollouts/spegel 11 项验证通过;**kruise 实测否决并卸载**——fail-closed 全局 pod webhook 在单副本 manager 崩溃期冻结全集群 Pod 创建),验证证据与坑册见 [`DEPLOY-RECORD-2026-08-20.md`](DEPLOY-RECORD-2026-08-20.md)(含「宿主 Mac 睡眠冻结客户机」对控制面重启风暴的定性,测试期建议 caffeinate);dragonflydb 原生 TLS 化(cert-manager 签发/6380 TCPRoute 直通/密码与 redis 同源),redis 组件 scale 0 关停留备;**重建复现性修缮**:`ADDON_CNPG` 勾选即全自动「算子→pg-main→ecommerce 库」(现集群幂等实测),openfga/dragonflydb 依赖修正,`ADDON_STRIMZI=false`(**Kafka 全家桶定稿退役**,NATS JetStream 替代,见 ecommerce TECH-RADAR §1)、`ADDON_MINIO=false`(集群内 minio 残留清除,定稿迁 SeaweedFS),config.env 补「重建须知」 |

### 重装准备:自动重建清单(对照代码核过,非自报)

拍板:**组件数据(本地 LVM 卷上的 PVC)不保留**;部署脚本与配置以本仓为唯一真相源。节点上写过的自定义配置均已入库脚本化,重装即自动重建:

| 节点文件/状态 | 重建来源 | 说明 |
|---|---|---|
| `/etc/containerd/certs.d/` | `bootstrap/files/certs.d/`(13 个 registry 的 hosts.toml)| `CONTAINERD_CERTS_SRC` 指向仓内目录,40 阶段整目录 `cp -a` 安装;同一脚本把 `config_path = '/etc/containerd/certs.d'` 写进 containerd config。08-06 段「其余 12 个 registry mirror 未生效」不再适用;重装后要复核仍按老段落的坑用 `crictl pull` + `ss -tnp`(`ctr` 默认不读 certs.d)。quay.io 保留 nju 镜像回退 |
| `/var/lib/kubelet/config.yaml` | 50 阶段 kubeadm init 生成的 `KubeletConfiguration`(maxPods=110、GracefulNodeShutdown 90s/30s) | worker join 后由集群自动下发,无需本地重复;设计与验证见 ecommerce `context/team/node-graceful-shutdown.md` |
| `/etc/systemd/logind.conf.d/zzz-kubelet.conf` | 50 阶段写 drop-in(`InhibitDelayMaxSec=90`) | `zzz-` 前缀保证字典序压过 unattended-upgrades 自带的 30s |
| runc/containerd/crictl/cilium/helm 等版本 | `config.env` 显式钉版 + `versions.lock` | 重复执行结果一致,离线包可携带 |
| sysctl/内核模块/limits/THP/IO 调度/静态 IP/hosts/chrony/sshd | 10/20 阶段幂等托管块 | 静态 IP 写独立 `/etc/netplan/99-k8s-static.yaml`,回滚只删该文件 |

重装前逐条过 `bootstrap/config.env` 尾部「重建须知」;其中两条已随本次对账订正:**#2 建库不再是手工步骤**(`PG_CREATE_MAIN_CLUSTER=true` 时 install.sh 自动 apply pg-cluster+pg-database,08-20 当日晚些的提交已自动化,注释此前未同步)、**#4 时序前置已解除**(ecommerce 的 goose migrations 体系已提交 `92be852`,重建灌库走其 `make migrate-cnpg-up`)。

- [ ] **重装前最后一步:节点现状 ↔ 仓库生成物 diff 一遍**(`/etc/containerd/certs.d/` ↔ `files/certs.d/`、`/var/lib/kubelet/config.yaml` ↔ 50 阶段模板),若节点上有过仓库外的手改,先回填 `config.env`/`files/` 再重装,防止手术痕迹随重装蒸发

### 重装后仅存的手动动作(非 git 状态,已知且接受)

- [x] ~~先把 STATE_DIR `creds/` 整目录带走~~ **2026-09-11 起不再是第一条**:凭据真相源迁到 OpenBao(`k8s/<CLUSTER_NAME>/<组件>`,ESO 物化),`creds/` 只剩 `OFFLINE=1` 降级路径与 `openbao-init`(它仍要带走或重 init)。重装后:`tools/openbao-seed.sh` → `components/_external/apply.sh` → 各组件 install.sh 自动切 ESO → `tools/config-center-harvest.sh`。手顺见 `tools/config-center/README.md`
- [ ] external-secrets 装好后**注入 AppRole 凭据**→密钥自动流回(Vault 在 VPS,真相源本就在集群外——这正是 08-17 L3 设计的兑现点)
- [ ] OpenBao 数据随集群亡:重新 init/unseal,`creds/openbao-init` 作废重生成(components/openbao README)
- [ ] `ADDON_NEWT` 如启用:Pangolin 面板站点凭据重配(组件 README)
- [ ] 应用层接回不归本安装器:沿用 ecommerce TODO「2026-08-19 集群重建后 GitOps 重新接线」runbook(config source Secret/tcr-pull-secret/pg-ca-cert → ArgoCD apply)+ `make migrate-cnpg-up` 建表 + config-center `scripts/deploy-k8s.sh` 与 bootstrap SQL 直灌

### 旧待办对账(下方各段条目,状态被后续事实改变;原文保留不改)

- **08-06 三段(Kafka/Debezium、Jaeger、可观测底座)的集群状态类条目整体作废**:所写集群已于 08-16 重建亡故,且 Strimzi/Kafka/Debezium 栈 08-20 定稿退役(`ADDON_STRIMZI=false`)——Connect 构建加速、build pod 资源、VPA 校准、Debezium 换 Final、metadataVersion 风险、broker PVC 钉节点、node1 untaint、entity-operator 重启排查等不再有载体;streaming-pipeline 仓随 Kafka 退役失去载体(其 GOIMAGE/namespace/明文密码三条同废,ecommerce TODO 搜索小节已记),替代实现为 ecommerce `pkg/outbox` + `pkg/searchindex` + NATS JetStream
- **minio/loki 凭据轮换 9 步 runbook 整段不再执行**:老集群 loki S3 key 已随集群死亡(08-17 段已记),MinIO root 08-17 已迁线上 Vault 经 ESO 物化,集群内 minio 08-20 定稿移除;日志侧现为 loki 组件 + victoria-logs/vector 双写过渡
- **ES/elastic-stack 旧条目整体作废**(索引 yellow、TLS 待决策、docker.elastic.co 加速):后续搜索链已改用 node3 Elasticsearch 并于 2026-09-03 切流；Meilisearch 于 2026-09-04 完整退役，安装器仅保留默认关闭的人工回滚能力
- 「缺文件 vs 集群对账机制」→ 应用侧已由 ArgoCD GitOps 覆盖;组件侧靠 install.sh 幂等 + `90-verify` 验收,imperative 残余风险知情保留
- 「collector 自监控无人抓」仍成立,载体变更:components/opentelemetry 按后端动态生成 pipelines,自采配置应改该组件
- 「遥测端点是否匿名可达」仍成立,范围以 components/gateway 路由约定 + 各组件 README 为准
- 仍有效不变:VPS msdnmm 家族口令逐个轮换、vault audit 轮转与 raft snapshot 进 cron、P1-D(vault UI 拆 router)、cloud-native-deploy/pipeline 仓 git 历史明文的重写决策(cloud-native-deploy 已并入本仓,其独立仓的去留一并决策)、Harbor 等待 v2.16.0 ARM64(文末 08-18 段,`ADDON_HARBOR=false` 且脚本有架构拦截)

## 2026-08-17(第二批) · L3 硬化 + 明文迁移:审查建议落地

同日下方「GitOps L3 落地」的续篇:四人审查团(改动清单/性能/安全/产品影响)给出的建议按用户拍板执行。

### 已执行

| 项 | 结果 |
|---|---|
| git filter-repo 重写本仓历史 | 抹除 install.sh 曾含的 VPS SSH 坐标;上下文串替换(裸 `34123` 会误伤 archive/citus CSV);重写后 HEAD 树哈希与原 HEAD 逐字节一致;已强推。**教训:从 filter-repo 产物仓直接 push 会因缺旧对象在协商阶段挂死,fetch 回工作仓再推秒过** |
| P1-A 专网隔离 | `vault_backend`(10.66.0.0/24;172.16-31 的 /16 已被本机占满,eth0 是腾讯 VPC 10.1.0.0/22)。gerbil 运行时 `network connect` 接入零中断;vault 重建后只在专网。**验证:pangolin_frontend 里的容器访问 vault:8200 = BLOCKED** |
| P1-B 审计 | `vault audit enable file`(logs/audit.log),开启状态持久于 storage;install.sh 幂等块 |
| P1-C XFF | listener 加 `x_forwarded_for_authorized_addrs=[10.66.0.0/24]`。**验证:audit 里 remote_address = 真实公网 IP 而非 traefik 内网 IP** |
| demo ExternalSecret | 集群实例已删(物化 Secret 随 Owner 联动消失);examples 文件改为 1h 模板 + 分级注释(性能审查:无 reloader 时 1m 纯空转) |
| raft snapshot | 迁移前/后各一份,存 Mac `lens077/vault-backups/`(时序:备份必须先于真实密钥迁入——迁入后「密钥可丢」前提即失效) |
| VPS minio root 轮换 | 旧密码属 msdnmm 家族(见下),已换强随机并写入 Vault `secret/vps/minio`;git 侧 compose 改占位符 |
| 集群 minio → Vault | `secret/k8s/minio`(新随机值)→ `components/minio/externalsecret.yaml` 物化 Secret `minio-root`(同名同键,Deployment 零改动);install.sh Vault 优先 + get_cred 降级;component.env `DEPENDS_ON="external-secrets"`;summary.sh 改读集群 Secret。**验证:Secret ownerRef=ExternalSecret,Pod env 哈希 = Secret 哈希 = Vault 值** |
| 全仓明文置换 | **730 处 / 124 文件**替换为 `<REDACTED-20260817>`:本仓(archive + components/*/examples 的 legacy 拷贝,含本文件 08-06 段的值引用)、cloud-native-deploy 全仓、pipeline 仓、docker-deploy/minio。archive「原样保留」原则为安全让路,特此记录 |

### 迁移中的关键发现:msdnmm 密码家族

审计五处明文时发现真正的问题比清单大:**`msdnmm` 系列密码在公开仓(本仓 + cloud-native-deploy)出现约 700 处**,横跨 casdoor/dragonfly/harbor/juicefs/redis/postgres/kafka-connect 的示例与脚本,而 **VPS 上活着的 minio 用的就是这个家族**(已轮换)。其余状态:

- 老集群消费者(loki S3 四组 key、minio123)已随集群重建死亡 —— 值作废,占位符只是卫生
- **ecommerce 仓(公开)的 20 份 `configs/{dev,pre}.yml` 也在家族里,本次刻意未动**:它有自己的 Config Center 单源迁移轨道(ecommerce TODO §96),混改会破坏其契约;需在该轨道内轮换
- docker-deploy(已转私有)里 casdoor/postgres/redis/gorse/pgsync 等 compose 仍是字面量真值:私有仓风险可控,**但 VPS 上这些服务的活口令与公开仓历史里的家族同源,逐个轮换列为待办**

### 待办(新增)

- [ ] **VPS 存活服务逐个轮换 msdnmm 家族口令**(casdoor/postgres/redis/gorse/consul/kafka…),轮换后写入 Vault `secret/vps/<svc>`,compose 改从环境/文件注入
- [ ] **cloud-native-deploy 与 pipeline 仓的 git 历史仍含明文**(HEAD 已清):值多数已死/已轮换,是否 filter-repo 重写待决策(公开仓、有外链引用,重写会改 hash)
- [ ] ecommerce 仓口令轮换(挂靠其 Config Center 轨道,见上)
- [ ] 安全审查 P1-D 未执行(用户未点名):vault UI 拆 router 挂 badger + traefik rateLimit
- [ ] audit.log 无轮转;raft snapshot 进 cron(当前手动两份)
- [ ] ESO chart 用户拍板**不钉版本**(跟最新),记录在案:重装行为随上游漂移属接受的取舍

## 2026-08-17 · GitOps L3 落地:线上 Vault + External Secrets Operator

### 决策

密钥层(L3)定案为**线上 Vault(真相源) + 集群内 ESO(搬运工)**,替代先前倾向的 Sealed Secrets:
集群处于反复重装期,真相源必须在集群外;VPS 公网可达还让 CI 与 compose 服务未来可共用同一后端。
集群重装后的恢复动作只有一件:重跑 external-secrets 组件并注入 AppRole 凭据,密钥自动流回。

### 部署事实

| 侧 | 内容 |
|---|---|
| VPS(pangolin 机) | `/home/docker/vault/`(docker-deploy 仓 `vault/`):hashicorp/vault:1.21.4,raft 单节点,不发布主机端口,挂 `pangolin_frontend` 网络 |
| 入口 | `https://vault.apikv.com`:traefik file provider 手写路由(**不挂 badger** —— ESO 是机器客户端,过不了 SSO 登录墙),ZeroSSL 泛证书,80→443 跳转 |
| Vault 内 | KV v2 @ `secret/`,AppRole `eso`(策略 `eso-read` 只读 `secret/data/*` + `secret/metadata/*`),凭据在 VPS `approle-eso.json`(0600,不入库) |
| 集群 | `components/external-secrets/`(chart,镜像 v2.9.0):ClusterSecretStore `vault`,roleRef/secretRef 均取自 Secret `vault-approle`(install.sh 从环境变量创建,**Git 里零凭据**);`ADDON_EXTERNAL_SECRETS="true"` 已进 config.env |

认证选 AppRole 而非 kubernetes auth,是反向可达性决定的:后者要 Vault 回连本集群 apiserver,
集群在 LAN 里公网够不着;AppRole 纯出站,方向与 newt 隧道一致。

### 验证(行为,非配置表面)

- 公网:`/v1/sys/health` initialized:true / sealed:false;http 302→https;证书 `*.apikv.com`(ZeroSSL,至 2026-10-27)
- 集群:ClusterSecretStore `Valid/ReadWrite/Ready=True`;`examples/externalsecret-demo.yaml` → Secret `demo-hello` 解码 `hello=world`
- **轮换传播**:Vault 侧 `kv put hello=rotated`(11:44:38Z)→ refreshTime 11:44:56Z → 集群 Secret 变 `rotated`,**18 秒**(refreshInterval=1m 内);注意物化更新不等于 Pod 重启,消费方要热更新需另配 reloader 类工具

### 过程中修掉的三类坑(均已写回文件注释)

1. **`bootstrap/lib/common.sh` 此前兑现不了「Mac 也能跑组件脚本」的承诺**:`getent` 在 macOS 不存在,
   组件脚本 set -eo pipefail 下 source 时 127 静默死(`2>/dev/null` 又吞了报错,`:-/root` 兜底永远走不到);
   `uname -m` 的 macOS 拼法 `arm64` 不在 detect_arch 的 case 里。两处已修。
2. **vault 官方镜像的两个属主坑**:`:ro` 挂载的 config 若是 0600 root,容器内 vault 用户(100:1000)读不了
   (entrypoint 想 chown 也改不动只读挂载);`/vault/data` 不在 entrypoint 的 chown 名单里(它只管自带的
   `/vault/file`),raft 的 bolt 文件直接 permission denied。install.sh 现在在宿主机侧 chmod/chown。
3. **脚本自身三连**:`vault status` 在 sealed 时退出码 2,pipefail 下 `$(v status | jq ... || echo true)`
   会把兜底值拼进捕获结果("true\ntrue");jq 的 `//` 把 false 当"空"(判 sealed 必须 `tostring`);
   `docker exec` 不带 `-i` 吃不到 heredoc(policy write 报 "'policy' parameter not supplied")。

### 环境观察

- **`*.nju.edu.cn` 镜像站当天整站 000**(Mac 与节点皆然,quay/ghcr 前缀同灭)——单点,不能当长期依赖。
- **节点直连 ghcr.io 当天可达**(/v2/ 返回 401 匿名响应,三镜像拉取成功)——上文 08-06「LAN 拉 ghcr
  必须代理」的结论不恒成立,时好时坏;values.yaml 里已留降级路径注释(NJU mirror / 经 Mac 转推 TCR)。

### 测试级取舍(集群重装期,已知且接受;正式化清单)

- [ ] unseal key 单份 + root token 同存 VPS `init.json`(0600)→ 正式化时 `operator rekey` 分片离机
- [ ] VPS/容器重启后 vault 回 sealed,需手动跑 `vault/unseal.sh` → 评估 auto-unseal(上游支持阿里云 KMS,无腾讯云)
- [ ] 无审计日志、无 raft snapshot 备份 → `vault audit enable file` + snapshot 进 cron 异地存
- [ ] secret_id 永不过期 → 怀疑泄漏即在 Vault 侧吊销重发,集群只需更新 Secret `vault-approle`

### 下一步(与 L4 汇合)

- [ ] **把五处明文迁入 Vault**(MinIO root、loki S3 key、streaming-pipeline 的 ES/DB 密码),清单与轮换
      runbook 见上方 08-06「需要修复 · 安全(P0)」——迁移顺便完成 runbook 第 8 步「清仓库为占位符」
- [ ] ExternalSecret CR 随组件清单进 Git,后续由 ArgoCD 同步(L3 与 L4 的汇合点)

## 2026-08-06 · Kafka/Debezium CDC 链路修复 + Strimzi 与 Kafka 升级

### 背景

排查始于一个看似无关的问题:「PD 给虚拟机分配了 256G,为什么只有 30G」。顺着查下去发现是**六个彼此独立的问题叠在一起**,共同导致 Debezium CDC 管道无法工作。按发现顺序:

1. **256G 磁盘并没有丢**。30G 是根分区(`ubuntu-vg/ubuntu-lv`),另有 192G 在 `sda4`/`lvmvg` 上给 OpenEBS,1G EFI + 2G /boot,合计正好 256G。`ubuntu-vg` 里还有 30.47G 从未分配 —— Ubuntu 安装器默认只把 LVM 空间的一半给 root。
2. **KafkaConnect 构建把根分区写满,触发驱逐循环**。Strimzi 生成的 buildah 命令硬编码 `--storage-driver=vfs`,vfs 不做 CoW、每层都是完整副本,实测吃掉约 7G。而 build pod `resources: {}` → ephemeral-storage request=0 → BestEffort → 在 kubelet 驱逐排序里**排第一位**(28 个 Pod 中)。于是它写满磁盘、又第一个被自己触发的驱逐杀掉,在 node2/node3 之间反复横跳。
3. **node1 冷缓存 + quay.io 跨境限速**。untaint node1 后 build pod 调度过去,而 node1 从未跑过这类负载(镜像数 14,node2 有 33),需冷拉 207MB。实测 quay.io 单连接会被逐渐限速到 **34KB/s**,Pod 卡在 `ContainerCreating` 27 分钟。
4. **`bootstrapServers` 指向不存在的 Service**。线上 CR 写的是 `my-cluster-kafka-plain-bootstrap:9092`,DNS 无法解析。Strimzi 的 **internal listener 不会生成各自的 bootstrap service** —— 所有内部监听器共用 `<cluster>-kafka-bootstrap`,靠端口区分;只有 external listener 才有 `<cluster>-kafka-<listener>-bootstrap`。这个名字是臆造的。(仓库文件里本来是对的,是线上漂移了。)
5. **`binary.handling.mode: utf8` 是无效值,且被 NPE 完全掩盖**。详见 `connect/examples/debezium-postgres-connector.yml` 里的注释。
6. **wal2json 残留槽 + pgoutput 需要 publication**。详见 `connect/examples/debezium-postgres-example.sql` 第 5 节。

### 集群变更

| 操作 | 对象 |
|---|---|
| 在线扩容 | 三节点 root LV `ubuntu-vg/ubuntu-lv` 30G → 60G(`lvextend -r -l +100%FREE`) |
| 升级 | Strimzi 算子 1.0.0 → **1.1.0** |
| 升级 | Kafka `my-cluster` 4.2.0 → **4.3.0**,metadataVersion 4.2-IV1 → **4.3-IV0** |
| 升级 | KafkaConnect `my-connect-cluster` 4.2.0 → **4.3.0**(镜像重建并推送 TCR) |
| 修正 | KafkaConnect `bootstrapServers` → `my-cluster-kafka-bootstrap:9092` |
| 修正 | KafkaConnector `binary.handling.mode` utf8 → **base64** |
| 新增 | KafkaConnector `publication.name` / `publication.autocreate.mode=disabled` / `slot.name` |
| 删除 | PostgreSQL 中残留的 wal2json 复制槽 `debezium_slot` |
| 新增 | PostgreSQL publication `dbz_publication FOR ALL TABLES`(超级用户建) |
| 新增 | 三节点 containerd 的 quay.io mirror → `quay.nju.edu.cn` |
| 补齐 | KafkaConnect 的 `resources` / `jvmOptions`(此前只在文件里,从未应用到集群) |
| 清理 | KafkaConnect worker config 里误放的 5 个 `database.*` 与 `topic.prefix` |

### 文件与集群对账时查出的两个问题(已一并处理)

同步仓库文件时用 `kubectl diff` 逐份对账,查出线上两处与文件不符:

**1. Connect 的 OOM 防护从未真正生效。** `debezium-postgres-connector-build.yml` 里那段长注释记录了「补上 resources 和 jvmOptions —— 在此之前它被 OOMKill 了 489 次」,但线上 `spec.resources` 和 `spec.jvmOptions` **都是空的** —— 那次修复只写进了文件,没有应用到集群。Pod 实际是 `qosClass=BestEffort`、`KAFKA_HEAP_OPTS` 只有 `-Xms128M` 而无 `-Xmx`,正是当初导致 489 次 OOMKill 的完全相同条件。当时它恰好跑在 node1(内存 requests 仅 4%)所以没暴露,一旦调度回 node2/node3 就会重演。

已应用,验证:`qosClass` BestEffort → **Burstable**,`KAFKA_HEAP_OPTS=-Xms256m -Xmx768m`,worker 启动日志的 `jvm.args` 确认 `-Xmx768m` 真正生效。

**2. worker config 里混着 5 个连接器级配置。** 线上 KafkaConnect 的 `spec.config` 里有 `database.hostname: postgres-service-host`(明显是没替换的占位符)、`database.user/password/dbname/port` 和 `topic.prefix`。这些属于 KafkaConnector,写在 worker config 里会被忽略,不影响功能,但占位符容易误导,且 `database.password` 明文入库不符合 `SECURITY.md`。仓库文件本来就没有这几行,是线上多出来的。已清除,worker config 现在只剩三个复制因子。

两项一起触发了一次 Connect 滚动重启,重启后连接器 `RUNNING`、task `RUNNING`、复制槽被正常重新接管(`active=true`,滞留 WAL 仍为 12kB)。

**教训**:仓库文件里写了修复并不等于集群里生效了。这次是靠 `kubectl diff` 逐份对账才发现,建议后续把这类对账固定下来(见下方待办)。

**扩容是无损的**:`ubuntu-vg` 只含 `/dev/sda3` 一个 PV,而 OpenEBS 数据在 `sda4`/`lvmvg` 这个**独立 VG** 上,`+100%FREE` 在物理层面就不可能触及。扩容后核对:三节点 lvmvg 容量 192G、free 值(192/155/158)与 LV 数量(0/5/5)逐字节未变,10 个 PVC 全部 Bound。

### 为什么必须升到 4.3.0

Debezium 3.7.0.Alpha1 的插件包自带 `connect-api-4.3.0.jar` / `kafka-clients-4.3.0.jar`,与当时 4.2.0 的 Connect 运行时错配。**需要匹配的是 Connect 运行时,不是 broker** —— 类加载冲突发生在 Connect 的 ConfigDef 上,Kafka 客户端与 broker 之间本就跨版本线兼容。broker 是顺带一起升的。

各版本自带的 connect-api(实测):3.5.1→4.1.1、3.5.2→4.1.2、3.6.0/3.6.1/3.7.0.Alpha1→4.3.0。分界在 3.5.x 与 3.6.x 之间。

### quay.io 镜像加速

直连 quay.io 实测 1.5MB/s 起,**单连接会被逐渐限速**(`ctr` 和 `docker` 都出现过十几分钟无实质进展),而新建连接又是快的。换用**南京大学开源镜像站** `quay.nju.edu.cn`(210.28.130.20,AS4538 CERNET)后达到 **10 MiB/s**,580MB 的两个镜像 44 秒拉完,约 20 倍提升。

手工预拉的做法(拉完重打 quay.io 标签,kubelet 即视为本地已有):

```bash
ctr -n k8s.io images pull --platform linux/arm64 quay.nju.edu.cn/strimzi/<repo>:<tag>
ctr -n k8s.io images tag --force quay.nju.edu.cn/strimzi/<repo>:<tag> quay.io/strimzi/<repo>:<tag>
```

持久配置写在各节点 `/etc/containerd/certs.d/quay.io/hosts.toml`(**不在本仓库**,属节点本地状态):

```toml
server = "https://quay.io"
[host."https://quay.nju.edu.cn"]
  capabilities = ["pull", "resolve"]
[host."https://quay.io"]
  capabilities = ["pull", "resolve"]
```

改完**不需要重启 containerd**,`certs.d` 是每次拉取时动态读取的。`server` 保留了回退路径,镜像站挂掉时只是退回慢速直连,不会拉取失败。

⚠️ **验证时容易踩的坑**:`ctr images pull` **默认不读 `certs.d`** —— 那个 `config_path` 挂在 `io.containerd.cri.v1.images` 插件下,只对经 CRI 的拉取(kubelet / `crictl`)生效,`ctr` 要显式加 `--hosts-dir`。用 `ctr` 验证会得出「mirror 没生效」的错误结论。**必须用 `crictl pull` 验证**,并配合 `ss -tnp` 看 containerd 实际连的对端 IP。

节点上另有 12 个其它 registry 的 `hosts.toml`(docker.io、ghcr.io、registry.k8s.io、docker.elastic.co 等),此前均未生效(实测 containerd 直连 Cloudflare 源站),**本次只修了 quay.io 一个**。

### 验证结果

- 三节点 root 分区 30G → 60G;kubelet summary API 显示驱逐余量从 9.8G 升至 26.6G
  (注:`kubectl get node` 的 `capacity.ephemeral-storage` 仍显示旧值 —— 那是 kubelet 启动时缓存的 machineInfo,**驱逐判断走的是 cadvisor 实时 statfs,不受影响**,无需重启 kubelet)
- Connect 运行时 jar 为 `connect-runtime-4.3.0` / `connect-api-4.3.0` / `kafka-clients-4.3.0`,与插件自带的 4.3.0 完全一致
- 复制槽 `debezium` / plugin=**pgoutput** / active=t / 滞留 WAL 仅 12kB(正常消费中)
- 连接器 `RUNNING`,task 0 `RUNNING`,KafkaConnector `Ready=True`
- CDC 主题从 6 个增至 **13 个**,共约 3566 条消息;抽样确认 `ExtractNewRecordState` 展平生效,中文/JSON/时间戳均正常
- 三节点 `crictl pull` 全部连向 210.28.130.20(南大站),199MB/37.9s ≈ 5.2MB/s

### 过程中的一次误操作(已修正)

应用 Strimzi 1.1.0 清单时只做了 `sed 's/namespace: myproject/namespace: kafka/g'`,但**官方 bundle 里的 Deployment / ServiceAccount / ConfigMap 三个资源根本没写 `namespace:` 字段**,于是落到了 `default` 命名空间,凭空多出一套算子。

影响已核实为零:那套算子的 `STRIMZI_NAMESPACE` 取自 `metadata.namespace`(=`default`),而 `default` 里没有任何 Kafka CR,它没做任何事。已删除三个资源并带 `-n kafka` 重新应用。**这正是 `examples/kafka-single-node.yml` 头部第 1 条警告过的同类陷阱**,避坑要点已写进 `strimzi-kafka/install.sh`。

### 仓库变更

```
kafka/strimzi-kafka/
  ~ install.sh                              补算子 1.0.0→1.1.0 升级步骤 + 命名空间陷阱 + 预拉镜像
  ~ examples/kafka-single-node.yml          version 4.2.0→4.3.0、metadataVersion 4.2-IV1→4.3-IV0
                                            + metadataVersion 不可逆的说明与取值查法
  ~ connect/examples/debezium-postgres-connector-build.yml
                                            version 4.2.0→4.3.0、镜像 tag 3.5.1→latest、
                                            插件 3.6.0.Beta1→3.7.0.Alpha1(与线上对齐)
                                            + vfs 放大和 buildah 不共享缓存两个坑
  ~ connect/examples/debezium-postgres-connector.yml
                                            binary.handling.mode utf8→base64 + NPE 排查路径、
                                            新增 publication.name / autocreate.mode / slot.name
  ~ connect/examples/debezium-postgres-example.sql
                                            更正 3.1 的错误假设(CREATE ON DATABASE 不足以建
                                            FOR ALL TABLES publication)、新增第 5 节
                                            publication 与复制槽治理
```

### CDC 端到端验证(2026-08-07)+ 发现一个静默丢删除的缺陷

对 `postgres-kafka-es-streaming-pipeline` 做了全量与断点续传的实测,两项均通过,但过程中发现**删除事件从未同步到 ES**。

**全量重建**:删掉 `ecommerce_products_spus` 索引后重启,日志出现 `Dynamic creation: index ... not found, creating...` 并重建 4 条,与 DB 一致。6 个索引最终计数 3/3/2/7/4/21,与 PG 逐表吻合。

**断点续传**:为排除全量直连 PG 的干扰,先置 `REINDEX_MODE=false`,使 ES 的写入只可能来自 Kafka。缩容到 0 后写入测试行,Kafka 侧 `LOG-END-OFFSET` 4→5、`CURRENT-OFFSET` 保持 4、`LAG=1`(消息被缓冲、位移被保留),ES 仍为 4 文档;恢复到 1 副本后位移推进到 5、LAG 归零,ES 变 5 文档且内容正确(`_id` 用 DB 主键,幂等)。

**缺陷:`transforms.unwrap` 的删除选项在 Debezium 3.x 已被重命名,旧名被静默忽略。**

| 旧选项(3.x 已移除) | 现选项 |
|---|---|
| `transforms.unwrap.delete.handling.mode` | `transforms.unwrap.delete.tombstone.handling.mode` |
| `transforms.unwrap.drop.tombstones` | 同上(两者合并) |

失败链是完全静默的:**Kafka Connect 对未知的 SMT 配置不发任何告警**(实测 Connect 日志里 `isn't a known config` 告警数为 0)→ 回落到默认值 `tombstone` → 删除事件在 Kafka 里是 **null value 消息** → 而消费者 `internal/kafka/consumer.go:68` 开头就是 `if len(msg.Value) == 0 { return nil }`,空值消息直接跳过并提交位移。

净效果:**删除永远同步不到 ES,而 LAG 归零、无任何报错**,所有监控指标都显示健康。实测复现:DELETE 一行后 ES 文档数不减、`_doc/<id>` 仍 `found: true`。**全量重建也修不掉** —— reindex 只按 DB 现有行写入,不会删除 ES 中多余的文档,孤儿需手工清理(本次已清理 id=6)。

改为 `delete.tombstone.handling.mode: rewrite` 后复测:插入 id=7 → ES 6 文档;删除 id=7 → ES 5 文档且 `found: false`,删除路径打通。

**排查手法值得记**:SMT 的可用配置项可以从 Connect 的 validate 端点问出来,比翻文档可靠 —— 传入含 `transforms` 的完整配置,返回的 `configs` 里会列出所有 `transforms.<别名>.*` 定义,不在列表里的就是会被静默忽略的。这次正是靠它确认两个旧选项已不存在。

测试数据已全部清理,DB 与 ES 最终一致(3/3/2/7/4/21),全部 topic LAG=0。

### 待办

- [x] ~~**`postgres-kafka-es-streaming-pipeline` 的删除处理需要加防御**。~~ **2026-08-07 已完成**。`consumer.go` 现在遇到 tombstone 会从 `msg.Key` 取主键删除 ES 文档;`indexer.go` 的删除改走 BulkIndexer(修掉「先写后删」的顺序竞态与 404 误报);主键解析改用 `UseNumber()`(避免 bigint 经 float64 中转变成科学计数法而删错文档)。新增 7 个单元测试。镜像已重建推送(`sha256:271baa52…` 之后的版本)。

      过程中踩到一个反直觉的点值得记:**tombstone 未必是零长度**。`value.converter` 是 JsonConverter 时,null value 被序列化成**字面量 `null` 这 4 个字节**,`len(msg.Value)==0` 判断不到。第一版修复就因此失效 —— 消息被当普通记录解析成 nil map,落到「No ID found」分支静默跳过,现象与完全没修一模一样。判断需同时覆盖零长度和字面量 `null`。

      验证:把连接器改回 `delete.tombstone.handling.mode: tombstone` 复现 tombstone,日志出现 `Tombstone at offset 11: deleting ecommerce_products_spus/_doc/9`,ES 中该文档 `found: false`。测毕已改回 `rewrite`,孤儿文档已清理,DB 与 ES 最终一致、总 LAG=0。
- [ ] **BulkIndexer 的 `NumWorkers=4` 仍可能导致同文档乱序**。各 worker 独立缓冲刷新,同一文档的 index/delete 可能被分到不同 worker。要彻底按文档有序,需 `NumWorkers=1`,或改用 ES 外部版本控制(`version_type=external`,拿 Kafka offset 或 Debezium LSN 当 version 让 ES 自行丢弃旧版本)。性能与强一致的取舍,待定。
- [ ] **该项目 Makefile 的 `--build-arg GOIMAGE` 与 Dockerfile 的 `ARG GO_IMAGE` 名字对不上**,build-arg 被静默忽略,实际一直用 Dockerfile 的默认值 `golang:1.26.1-alpine3.22`。目前"歪打正着"—— 该默认值恰好匹配 `go.mod` 的 `go 1.26.1`,而 Makefile 里写的 `1.25.8` 若真生效反而编不动。改名字前要先把 Makefile 的版本一并对齐。
- [ ] **该项目的 `deploy.yaml` 没有 `namespace` 字段**。当前实际跑在 `default` 命名空间(57 天),与 `kafka` / `elastic-stack` 等其它组件不一致,且 `kubectl apply` 会随当前 context 漂移。与本文件记录的 Strimzi bundle 是同类陷阱,建议显式写死命名空间。
- [ ] **该项目的 `deploy.yaml` 里 ES 密码和 DB 密码均为明文**,不符合 `SECURITY.md`,应改为 Secret 引用。
- [ ] **ES 索引仍是 yellow**(单节点无处放副本),与本文件上方 elastic-stack 条目是同一问题。
- [ ] **`debezium-postgres-tls-connector-build.yml` 未同步**。该文件同样含 `version: 4.2.0` 和旧的插件 URL,但线上没有对应的 TLS 版部署,未验证过,故本次未改。启用前需一并更新。
- [ ] **KafkaConnect 构建仍未加速**。buildah 读的是容器内 `/etc/containers/registries.conf`,与 containerd 的 certs.d 是两套配置,本次 mirror 改动对构建**无效**。可通过 `spec.template.buildPod.volumes` + `buildContainer.volumeMounts` 挂 ConfigMap 解决(Strimzi 1.1.0 的 CRD 已确认支持这两个字段)。
- [ ] **build pod 缺 ephemeral-storage 的 requests/limits**。目前 `resources: {}` 使其为 BestEffort,永远排在驱逐第一位。扩容到 60G 后余量充足,但这是治标;加上 requests 才能让调度器真正为它预留空间。注意这与上面刚补齐的 `spec.resources` 是**两回事** —— 那个作用于 Connect worker 容器,build pod 的资源要通过 `spec.build` 相关字段单独设置。
- [ ] **缺少「文件 vs 集群」的对账机制**。本次靠人工 `kubectl diff` 才发现 Connect 的 OOM 修复从未应用。整个仓库是 imperative 的 `install.sh` + 示例 YAML,没有任何机制保证文件与集群一致(同样的问题在上文可观测性条目里也记过)。最低成本的改进是加一个对所有关键 CR 跑 `kubectl diff` 的脚本;彻底的做法是纳入 GitOps。
- [ ] **`resources` 的取值待用 VPA 校准**。当前 1Gi / `-Xmx768m` 是 2026-08-06 按实测 RSS 拍的。`debezium-postgres-connector-build.yml` 的注释里提到配套挂了一个 `updateMode: Off` 的 VPA(`vpa/examples/example1/kafka-connect.yml`),原计划一周后取推荐值回来校准 —— 但由于该配置此前根本没应用到集群,**VPA 观察到的是无 limit 状态下的行为**,推荐值需重新积累。
- [ ] **Debezium 用的是 Alpha 版**。3.7.0.Alpha1 若要承载重要 CDC 数据,建议换成 3.6.1.Final(同样自带 4.3.0,与当前 Connect 运行时匹配)。
- [ ] **其余 12 个 registry 的 mirror 仍未生效**。node 上 `certs.d` 里 docker.io、ghcr.io、registry.k8s.io、docker.elastic.co 等的 `hosts.toml` 实测均未起作用(containerd 仍直连源站),本次只修了 quay.io。上面「镜像拉取异常缓慢」提到的 Kibana 拉取慢就属于 `docker.elastic.co` 这一类。

### 已知风险

- [ ] **metadataVersion 已单向提升至 4.3-IV0,无法降回 4.2**。本次因明确不需要保留数据而一步到位;**后续同类升级建议分两步** —— 先只改 `version`(此时仍可回退),观察稳定后再提 `metadataVersion`。
- [ ] **broker 被 PVC 钉在 node3**。`openebs-lvmpv` 是节点本地卷,`my-cluster-dual-role-0` 换不了节点,而 node3 内存 requests 已占 86%。与 jaeger/loki 是同类问题。
- [ ] **node1 已被 untaint,控制平面节点会持续接收普通负载**。这是为了给 build pod 腾地方而做的,但副作用是后续所有工作负载都可能调度上去。需确认这是否是想要的长期状态。
- [ ] **集群存在广泛的重启异常,与本次工作无关**:`entity-operator` 155 次、`openebs-lvm-localpv-controller` 146 次、`strimzi-cluster-operator` 36 次(升级前)、`kafka-ui` 32 次。这个频率不正常,值得单独排查。

---

## 2026-08-06 · 仓库入口与开源协作文档

- [x] 根 `README.md` 已按现有目录和当前 Jaeger / Gateway / OpenTelemetry 部署基线重写为中文入口。
- [x] 已补充贡献指南与安全策略，明确凭据禁止入库、配置说明和安全问题报告方式。
- [ ] 新增或调整组件的实际部署方式时，仍需同步更新根 README、组件 README 和本文件中的部署事实。

## 2026-08-06 · Jaeger 去 Elasticsearch 化 + 失效网关配置清理

### 背景

Jaeger 原先以 Elasticsearch 为 trace 后端。该依赖带来三个实际问题:ES 不可用时 jaeger 跟着退出(pod 累计重启 **112 次**,`exitCode 1`);单节点 ES 上 jaeger 索引产生 50 个永远无法分配的副本分片(占集群 56 个 unassigned 的绝大部分);values 里硬编码了两处明文 ES 密码。

目标是解除 jaeger 对 ES 的依赖。**ES 本身继续保留** —— 其中还有 `ecommerce_orders_*`、`ecommerce_products_*` 业务索引和 Kibana。

### 集群变更

| 操作 | 对象 |
|---|---|
| 卸载 | Helm release `jaeger`(chart `jaeger-4.11.0`)@ `observability` |
| 新建 | ServiceAccount / PVC(`jaeger-badger` 5Gi)/ ConfigMap(`jaeger-config`)/ Deployment / Service |
| 删除 | GRPCRoute `jaeger-grpc-route` @ `observability`(55 天从未生效) |
| 删除 | ES 中 10 个 `ecommerce-jaeger-*` 索引 |

存储后端改为 badger(节点本地 PVC),`ttl.spans: 168h` 对齐原 `esIndexCleaner.numberOfDays: 7`。随 Helm 卸载一并消失的还有 `jaeger-es-index-cleaner` CronJob。

**对外行为保持一致**:Service 名、14 个端口(名称/端口号/appProtocol)、receivers(otlp、jaeger、zipkin)、processors、pipeline、`:8888` 自身指标端点全部逐字未变,otel-collector 与所有路由无需改动。唯一变化是 ClusterIP 重新分配(`10.100.15.3` → `10.109.117.7`),消费方均走 DNS 或 backendRef 名称,不受影响。

ES 中 7 天约 17MB 的历史 trace 已确认无需保留,未做迁移。

### 验证结果

- `install.sh` 三条断言全过:PVC 已挂载 / 后端为 badger 且日志无 ES / Service 端口数为 14
- 端到端:经真实链路 otel-collector → jaeger 打入 trace,再按 traceId 查回成功
- **重启后数据仍在**:`rollout restart` 后 Pod 换名,同一 traceId 依然查得到
- HTTPRoute `jaeger-ui-route` / `jaeger-http-route` 在 Service 重建后仍为 `Accepted` + `ResolvedRefs=True`
- 日志中 error/warn 计数为 0;迁移后运行至今 0 重启
- ES unassigned 分片 **56 → 6**,6 个业务索引完好无损

配置正确性用反证法确认过:故意插入不存在的 key,jaeger 报 `has invalid keys`,证明解析是严格的 —— 因此 `ttl.spans` 是被真正识别的配置项,而非被静默忽略。

### 为什么放弃 Helm

chart 4.11.0 的 Deployment 模板没有 `extraVolumes` / `extraVolumeMounts` 钩子,badger 挂 PVC 只能靠 post-renderer 绕过。实测该路线代价过高:

- node101 是 **Helm v4**,`--post-renderer` 不再接受可执行文件路径,只认 `postrenderer/v1` 插件(机器本地状态,不在仓库里)
- **漏加 `--post-renderer` 会静默丢失持久化**:实测带参数安装时 PVC 挂载数为 1,升级时漏掉参数后 `helm upgrade` 依然成功退出、Pod 照常 Ready,挂载数变成 0,badger 转写容器可写层,全程无任何报错
- **kustomize patch 目标匹配不到时同样静默 no-op**(helm 退出 0、渲染 347 行、patch 内容 0 处),而该 chart 的 NOTES 自称 `EXPERIMENTAL`,资源命名一变 patch 就无声失效

为一份可丢弃的 trace 数据引入两种静默降级故障模式,不划算。

### 仓库变更

```
jaeger/
  + README.md                          目录说明 + 变更记录
  + manifests/                         01-sa / 02-pvc / 03-cm / 04-deploy / 05-svc
                                       + install.sh(含 3 条硬断言)+ README.md
  ~ helm/ → gateway/                   Helm 废弃后其中只剩 Route 清单,更名
  - helm/install.sh                    危险:再次执行会用 ES 装一个 helm release 与现有 Deployment 打架
  - helm/memory.yaml                   旧版 v1 chart 的 values,与 4.x 结构不兼容
  - helm/examples/jaeger-trace-to-es-store.yml
  - helm/{grpc-route,gateway,certificate}.yml   失效的 observability-gateway 三件套
  - helm/gateway.sh                    创建的 elastic-gateway / jaeger-route 均不存在,
                                       且会与现有 jaeger-ui-route 撞域名

opentelemetry/server/helm/collector/examples/
  ~ configs/jaeger-es-loki-vm.yml → jaeger-loki-vm.yml    名字里的 es 已不成立
  - gateway/{gateway,certificate,root-ca,issuer}.yml      整条自签 CA 链从未 apply
  - gateway/get-tls.sh                                    要读的 Secret 不存在,必然报错

elastic-stack/
  - 02-gateway.sh                      见下
  - examples/gateway.yml               elastic-gateway HTTP:80,集群中不存在
  - examples/tls/tls-gateway.yml       elastic-gateway HTTPS:443,同上
  - examples/tls/certificate.yml       引用的 ClusterIssuer selfsigned-issuer 不存在
  ~ examples/kibana-httproute.yml      校正为与线上 kibana-https-route 一致
```

otel-collector 的配置**无需功能性改动** —— 它只与 Jaeger 的 Service 通信,不接触存储后端。只改了文件名和一处注释。

`elastic-stack/02-gateway.sh` 除失效外还有三处会造成实际损害:生成 `es-gateway.yml` 却 `apply -f gateway.yml`;创建的 `elasticsearch-route` 与线上同名同命名空间但 parentRef 指向不存在的网关,跑一次就会打断 `es.dev.test` 的外部访问;还会把 `es-httproute.yml` / `kibana-httproute.yml` 覆盖写到当前目录。

---

## 待办

### 需要验证

- [ ] **真实应用链路未验证**。`ecommerce` 命名空间当前为空(无任何工作负载),迁移后只用合成 trace 验证过。应用恢复后需重新确认业务 trace 能正常写入并查询。
- [ ] **badger TTL 未经时间验证**。`ttl.spans: 168h` 的配置有效性已确认,但"7 天后旧数据确实被清除"需运行满一周后核对 PVC 用量(`kubectl exec deploy/jaeger -- du -sh /badger`)。

### 已知风险

- [ ] **jaeger 被 PVC 钉在单个节点**。`openebs-lvmpv` 是节点本地卷 + `WaitForFirstConsumer`,该节点故障时 Pod 无法漂移。这是换取持久化的代价;trace 属可丢数据,当前判断为可接受,但需要知情。
- [ ] **改 ConfigMap 后必须手动重启**,不再有 Helm 的 checksum 注解自动触发:
      `kubectl rollout restart deployment/jaeger -n observability`。
      可考虑加 checksum 注解或改用 kustomize 的 configMapGenerator。

### 遗留失效配置

- [ ] **`opentelemetry/server/helm/config-otel-collector.sh` 已失效**。它引用 `jaeger-collector.<ns>.svc.cluster.local:4317/4318`,集群中不存在该 Service(只有 `jaeger`)。待修正或删除。
- [ ] **`jaeger/test/grpc/main.go` 指向不存在的端点**。目标为 `otlp-grpc.dev.test:443`,该域名无任何路由。改指 `otel-collector` 的 LoadBalancer(`192.168.3.117:4317`),或补一条路由。
- [ ] **`jaeger/gateway/examples/rbac.yml` 位置不当**。内容是 otel-collector 的 ClusterRole/Binding,与 jaeger 无关,宜移至 opentelemetry 目录下。

### 待决策

- [ ] **ES 集群仍为 yellow**。清理 jaeger 索引后剩 6 个 unassigned,来自 6 个业务索引的副本分片 —— 单节点 ES 无处安放。需决定:把业务索引 `number_of_replicas` 设为 0,或给 ES 加节点。这是 ES 自身的单节点配置问题,与 jaeger 无关。
- [ ] **elastic-stack 的 TLS 方案已随清理移除**。目前 ES / Kibana 仅通过 `cilium-gateway` 的 HTTP listener 暴露(`es.dev.test`、`kibana.dev.test`)。若需要 TLS,需重新规划 —— 原先那套 `elastic-gateway` + 自签证书从未生效过,不要直接照抄。

### 环境观察

- [x] ~~**镜像拉取异常缓慢**。两次独立观察:`curlimages/curl` 在 node3 上超过 5 分钟未拉完;Kibana 滚动更新的新 Pod 在 node2 拉取 `docker.elastic.co/kibana/kibana:9.4.0` 时长时间停留在 `Init:0/1`(无报错事件,纯粹是拉取中)。可能值得排查 registry 连通性或配置镜像加速。~~ **2026-08-06 已定位并解决 quay.io 部分**,见下方「quay.io 镜像加速」条目。`docker.elastic.co` 尚未处理,同样的手法可以照搬。

---

## 2026-08-06 · 可观测性「统一关联底座」评审:基础设施侧待办

### 背景

配套的 ecommerce 仓做了一轮「五维(指标/日志/链路/事件/变更)统一采集·存储·查看·分析」目标达成度的对抗评审(集群实测 + 双模型,全文 `ecommerce/observability/OBSERVABILITY_REVIEW_20260806.md`),其中若干缺陷的根因在**本仓的部署清单**,归到这里。凡涉及集群地址/内部域名/凭据的,均按 `SECURITY.md` 只写文件路径、不复述敏感值。

### 需要修复 · 安全(P0)

- [x] ~~**fluent-bit 手机号脱敏是空操作 + `Keep_Log On` 保留原始明文(PII 泄漏)**。~~ **2026-08-18 已修复**：正式组件改用 Lua 支持的逐位模式，并配置 `Merge_Log On` + `Keep_Log Off`，不再把未脱敏的原始 `log` 字段一并发送到 Loki。
- [x] ~~**脱敏只匹配顶层 `email`/`phone` 两个键**。~~ **2026-08-18 已修复已知值模式**：新 Lua 过滤器递归扫描嵌套 table 中的所有字符串值，统一遮蔽邮箱与 11 位手机号。它不是完整的 DLP 方案，bearer token、银行卡号和业务专有标识仍需按数据分类继续补规则。
- [ ] **对象存储凭据明文入库,违反本仓 `SECURITY.md`**。两处泄漏:①MinIO **root** 凭据明文写在 `minio/yaml/single.yaml:60-63`(`MINIO_ROOT_USER=admin` / `MINIO_ROOT_PASSWORD=<REDACTED-20260817>`,env value);②loki 用的 **S3 access key** 明文散落 4 处——`loki/helm/other/install.sh:43,49,51`、`loki/helm/other/new-values.yaml`、`loki/helm/monolithic mode/install.sh:84-85`、`loki/helm/monolithic mode/examples/minio-values.yml`(值不在此复述)。线上是 `single.yaml` 单副本(minio ns,`deployment/minio`,image `pgsty/minio`,S3 端点 `minio-service.minio.svc:9000`),loki-0 是 monolithic 版、实际用 `install.sh:84-85` 那把 key。按 `SECURITY.md`「凭据泄露处置」——**删文件或补一次「删密码」提交都不足以撤销,旧凭据必须先在 MinIO 侧失效**。执行步骤:

  轮换 + 改 Secret 引用 runbook(逐条勾):

  - [ ] **0. 确认范围**:root(single.yaml)与 S3 key(loki 4 文件)都要换;先确认 loki-0 实际读的是 monolithic 那把(`A3Uh…`),`other/` 那份 key 若无工作负载引用则只作历史泄漏处理。
  - [ ] **1. 进 mc**:`kubectl -n minio run mc --rm -it --image=minio/mc --restart=Never -- sh`,进去后 `mc alias set m http://minio-service.minio.svc:9000 admin <REDACTED-20260817>`(用旧 root 临时登录;或用 console :9090)。
  - [ ] **2. 为 loki 建最小权限账户**:只授 loki bucket 的读写,而非拿 root 当 S3 key。先写一份仅含 `s3:*` on `arn:aws:s3:::loki/*` + `arn:aws:s3:::loki` 的 policy(`mc admin policy create m loki-rw ./loki-rw.json`),再 `mc admin user svcacct add --access-key <新AK> --secret-key <新SK> m admin`(服务账户)或 `mc admin user add m <新AK> <新SK>` + `mc admin policy attach m loki-rw --user <新AK>`。记下新 AK/SK。
  - [ ] **3. 轮换 root**:新建 `minio-root` Secret(`kubectl -n minio create secret generic minio-root --from-literal=MINIO_ROOT_USER=<新root> --from-literal=MINIO_ROOT_PASSWORD=<新强口令≥16位>`),把 `single.yaml:60-63` 的两个 env 改成 `valueFrom.secretKeyRef` 指向它,`kubectl apply` 后 `kubectl -n minio rollout restart deploy/minio`。(pgsty/minio 的 root 来自 env,重启即生效;若已存在其它数据请先确认重启不影响。)
  - [ ] **4. 建 loki 的 S3 Secret**:`kubectl -n loki create secret generic loki-s3 --from-literal=AWS_ACCESS_KEY_ID=<新AK> --from-literal=AWS_SECRET_ACCESS_KEY=<新SK>`。
  - [ ] **5. 改 Loki values 去内联**:删掉 `loki-monolithic-mode-values.yml`(即 `monolithic mode/install.sh` heredoc 写出的那份)里 s3 段的 `accessKeyId`/`secretAccessKey` 两行,改由环境变量注入——`loki.storage.s3` 只留 `endpoint`/`bucketnames`/`s3ForcePathStyle`,并加 `loki.extraEnvFrom: [{secretRef: {name: loki-s3}}]`。Loki 的 S3 SDK 会自动读 `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` env;若坚持在 config 里写 `${AWS_ACCESS_KEY_ID}` 占位,则必须给容器加 `-config.expand-env=true`(`loki.extraArgs`),否则 `${VAR}` 不展开会当字面量。
  - [ ] **6. 上线并验证**:`helm upgrade` loki + `kubectl -n loki rollout restart statefulset/loki`;写一条日志→按标签查回;`kubectl -n loki logs loki-0 | grep -Ei 'AccessDenied|SignatureDoesNotMatch|InvalidAccessKeyId'` 应为空。
  - [ ] **7. 停用旧凭据**:回 mc `mc admin user svcacct rm m <旧AK>` 或 `mc admin user remove m <旧AK>`,并确认旧 root(`admin/<REDACTED-20260817>`)已随第 3 步重启失效;再观察 loki 仍正常写读。
  - [ ] **8. 清仓库为占位符**:把上述 5 个文件(single.yaml + loki 4 文件)里的真实值全改成 `<SET_VIA_SECRET>` 之类占位,并在各自 README/注释里写明「凭据经 Secret 注入,勿写真值」。
  - [ ] **9. 历史撤销评估**:旧凭据已在第 7 步失效即为主要缓解;若本仓推到公开远端,按 `SECURITY.md` 评估是否 `git filter-repo` 重写历史清除 `A3Uh…`/`z4mY…`/`<REDACTED-20260817>` 等串,否则依赖「已轮换失效」。
- [ ] **遥测端点是否匿名可达需核实(PLAUSIBLE)**。`victoriametrics/single/httproute.yaml`、`jaeger/gateway/*.yml`、`loki/**`、`grafana/helm/httproute.yaml`、`kafka/kafka-ui/**`、`minio/**` 均有 Gateway API 路由。VM-single / Jaeger 默认无鉴权,若网关前未挂 AuthorizationPolicy/认证,LAN 客户端即可查询敏感日志或伪造 metric/log/trace 撑爆存储。`SECURITY.md` 已明确「不要因为示例方便而开放匿名管理接口」,需逐条确认这些路由前是否有认证。

### 管道缺陷

- [x] ~~**fluent-bit k8s 标签失效，日志无法按 pod 下钻**。~~ **2026-08-18 已修复**：正式组件直接使用 `$kubernetes['namespace_name']` 等嵌套 record accessor；namespace/container 作为低基数 Loki 标签，pod/node 写入 Loki 3 structured metadata，避免把 pod 名提升为索引标签。
- [x] ~~**fluent-bit 只采日志、不采指标，与文档「采集应用和系统指标」不符**。~~ **2026-08-18 已澄清职责**：Fluent Bit 仅采集 Kubernetes 容器日志，节点指标继续由既有 OTel Collector `host_metrics` receiver 采集，避免同一指标重复入库。
- [ ] **collector 自监控无人抓,「遥测有没有半路丢」无法回答**。`opentelemetry/server/helm/collector/examples/configs/jaeger-loki-vm.yml` 里 collector 的 `:8888` self-telemetry 是 Prometheus pull,但没有任何 receiver 采它。补 `prometheus` receiver 自采 `127.0.0.1:8888`,基础设施盘补 accepted/sent/send_failed + 队列深度。(与 ecommerce TODO §234 对应,配置改动在本仓。)
- [ ] **fluent-bit 在事故时仍可能静默丢弃超长日志**。**2026-08-18 已完成部分缓解**：移除全局 throttle，启用 hostPath 文件系统缓冲、2 GiB 队列和无限输出重试，并暴露 Fluent Bit Prometheus 指标。为防止单行撑爆内存，超过 2 MiB 的日志仍会由 `Skip_Long_Lines On` 跳过；后续需为该边界补告警或 dead-letter，并完成上一条 collector 自监控。

### 已知风险

- [ ] **可观测存储栈无生产级 HA**。VictoriaMetrics(`victoriametrics/single/`,single + 本地 PV)、Loki(single-binary)、Grafana 均单副本;Jaeger 单副本 + badger 本地盘(已在上文「jaeger 被 PVC 钉在单节点」记过)。承载卷的节点故障时 Pod 无法带数据漂移——恰在需要诊断时丢 trace/metric。需评估各自的多副本/远端存储路径(VM cluster 版、Loki 分布式 + 对象存储、Grafana 多副本 + 外部 DB)。
- [ ] **整个可观测栈在 imperative `install.sh` 里,未纳 GitOps**。collector/fluent-bit/loki/VM/jaeger/grafana 全靠脚本 `helm upgrade`,loki 的 values 还在节点上手改过、fluent-bit 镜像曾被 `kubectl patch` 后又被 `helm upgrade` 冲回(造成约 4 分钟采集中断)。与 ecommerce 应用走 ArgoCD 不一致,漂移无人对账。评估把这些纳入 argo 或至少让 values 成为唯一事实源。

### 待决策

- [ ] **事件/变更两维目前无采集组件**。集群无 kube-state-metrics、无 k8s event exporter,Kubernetes 事件、Pod 状态、部署变更都进不了数据面。是否在本仓补 `k8s_cluster`/`k8s_events` receiver 或独立 event-exporter,与 ecommerce TODO §235「k8s 视角」一并规划(注意基数控制别带 pod 名、DaemonSet 下 `k8s_cluster` 要配 leader elector)。

---

## 2026-08-18 · Harbor ARM64 发布阻塞

- [ ] **等待 Harbor 官方 v2.16.0 ARM64 release 后再启用组件**。两台节点都是 ARM64；实测官方
  `v2.15.2` 镜像启动即报 `exec format error`。Harbor 维护者在
  [#23558](https://github.com/goharbor/harbor/issues/23558) 和
  [#23674](https://github.com/goharbor/harbor/issues/23674) 确认 ARM64 从 v2.16.0 开始发布。
  已卸载失败 release、删除外部路由并保留五个 PVC、管理员 Secret、加密 Secret 与节点凭据；
  `ADDON_HARBOR=false`，安装脚本会在任何集群写操作前检查 chart `appVersion` 和节点架构。

---

## 2026-08-21 · GracefulNodeShutdown 预算一致性

- [x] `KUBELET_SHUTDOWN_GRACE` 成为 logind 总预算的唯一配置入口。50 阶段将整数
      `h/m/s` 组合换算为秒，生成 `InhibitDelayMaxSec`，并在写入前校验关键 Pod 预算和
      已运行的 kubelet 配置。步骤校验与 90 阶段验收还会比对 drop-in、login1 D-Bus
      运行值和 `/var/lib/kubelet/config.yaml`；回归测试覆盖合法值、非法值和漂移场景。
- [x] `KCM_TERMINATED_POD_GC_THRESHOLD=100` 取代 kube-controller-manager 的默认
      `12500`。新建控制面由 kubeadm 生成参数；已有控制面按次备份并原子更新静态清单，
      只定向修改 live ClusterConfiguration 的对应 extraArg，中途失败同时回滚。50/90 阶段
      硬校验持久配置、运行参数和 Ready，终态数量仅作有界观察，避免活跃集群误报。
      `0` 和负数会关闭 GC，安装器直接拒绝，避免为隐藏终态 Pod 而关闭优雅关机或 PodGC。
- [x] 部署后 90 阶段曾被 2026-08-21 的 VPA `Failed/Terminated` 历史 Pod 误挡。健康检查
      改为只阻断未在删除中且仍应活动的 Pending、Unknown 或 Running/NotReady Pod；终态历史
      继续交给 PodGC，不再把 `Error` 展示状态误判为当前控制面故障。修复后 node101 全量
      90 阶段在 85 秒内通过控制面、Cilium、系统调优、90s/30s、PodGC、PVC、LoadBalancer 和
      metrics/logs/traces 冒烟，终态 Pod 保持 `100/100`。
