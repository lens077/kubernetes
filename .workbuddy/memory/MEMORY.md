# 项目长期记忆 —— kubernetes 集群

> 真相源：拓扑 `context/team/topology.md`+`hosts/`；规范 `context/INDEX.md`；进度 `TODO.md`；版本 `context/team/upgrade-order.md`。以下只记易踩坑与判据，细节看文末索引。

## 拓扑速记
- SSH：k1/k2/k3（机房 10.10.21.161-163，4C/9.3GiB/单 150G 机械盘），node1–node7（云）。边缘入口 2026-12-12 起 **node7**（106.55.46.23:38413，pangolin 1.28.3+traefik 3.8.0+crowdsec+SafeLine，12 容器）；node3 退为业务后端 + newt(site15)，DNS `*.apikv.com` 已切 node7；node1 退役仅留 bouncer+fail2ban。
- **单控制面 k1**（etcd 单成员）；API `https://211.144.221.229:6443` 公网 NAT 到 k1，无内部 VIP；k3 内核 7.0.0-38（k1/k2=48）。本地 `kubectl` 已可用（`~/.kube/config`）；IO 风暴期改 k1 内网 `KUBECONFIG=/etc/kubernetes/admin.conf`。
- siteId：1=node1-local(local)、5=node2、6=mac、11=k8s、12=k1、13=k2、14=k3、15=node3、19=Windows(长期离线)、20=node1(退役但客户端在线)、21=mac、22=node7(12-14 补装 self-newt；node7 同时是 Pangolin 服务端+主机级 newt 客户端，暂无 target 指向)。站点 online 以 node7 服务端为准：本机 `components/newt/newt-host.sh list`（node3 / node1 的 `check_sites.py` 读冻结旧 db，结论过期）。

## 必查铁律
- 迁入口：①云防火墙（Lighthouse）放行 UDP 51820/21820/30003 + TCP 30001,2,4,5（ufw≠云防火墙，缺 UDP→newt 全断→502，`nc -u` 假成功，判据 `tcpdump -ni any udp port 51820`）；②`:latest` 镜像须 node3 save→node7 load（漂移致 WG 异常）；③切 DNS 后各机 flush-caches + restart newt，k8s rollout restart deploy/newt，判据 `Server version: 1.28.3`；④清 `/tmp/newt-*` 孤儿进程（`pkill -x newt` 杀不到）。
- 升服务端前先升所有 newt；Pangolin 与 newt 版本线独立（newt 最新 1.22.2，没有 1.28.3）。1.28.x 端口：3000 API / 3001 internal / 3002 UI / 3005 AI。schema 迁移用 `sqlite3.backup()` 快照；k1 仓库副本是历史独立拷贝，改 manifest 要在 k1 本地改。
- 凭据不入库（OpenBao + ESO）；不可逆动作需授权，授权后直接做。机房拉 GitHub 用 ghfast.top；换版本先逐节点 `crictl pull`。
- **本地配置是线上配置的唯一真相源（local-first，AGENTS 硬规则 8）**：本地 kubectl/helm 能直达远端集群，但改线上配置必须先改仓库内对应配置文件（`components/<x>/values.yaml`、`manifests/`、`rules/`、`bootstrap/*.env`）再 apply；禁止 `kubectl edit/patch/set`、`helm upgrade --set` 只改线上。线上改动若成立当天回写本地，应急直改在 `TODO.md` 登记回写项。门禁 `verify-context.sh`（全量与 pre-commit 快检都跑）的 LIVE-DRIFT 会比对仓库声明 `HELM_CHART` 的 release 线上实配 vs 本地 `values.yaml` 渲染（auto：helm 不在/集群不可达跳过；存量漂移基线 `baselines/live-drift.baseline.txt`；`opentelemetry(-node)` 因 install.sh `-f "$dyn"` 在跳过名单）。2026-12-31 已回写 vector/kyverno/external-secrets/tetragon 本地 values，openbao/spegel 留基线待维护窗口。

## 判障速查
- 502/403 先查 `targets.siteId`：target 的 127.0.0.1 是「该 site 的 localhost」；siteId=1 local 不经 newt。`gateway.apikv.com/` 404、`auth.apikv.com` 404、`crowdsec.apikv.com/health` 403 均预期。三域名：config(200)/config-api(healthz 200)/gateway(readyz)。
- `silo-api.apikv.com` → siteId=11 的 k8s MinIO（10.10.31.240:443→minio-service:9000），**不是 node2**；匿名 AccessDenied 正常。`cat/getcat`=mac、`pdsink`=Windows 离线、`stream`(local 僵尸)、`minio`(node2 403) 均非故障。
- 容器化 PG 卡 crash recovery + checkpoint `Permission denied`：查 `journalctl -k | grep apparmor.*DENIED`（containerd 默认 profile 拒跨进程 signal；7.0.0-38 上自签发 SIGHUP 也 EPERM）。修：securityContext `appArmorProfile.type: Unconfined` 重建 Pod；放宽 liveness 无效。
- casdoor 502 + 容器 `restarting`（12-14 挂 4 天 ×4476 次）：`docker logs casdoor` 见 `tls: failed to verify certificate after <date>` → node3 PG `server.crt` 过期（曾游离 node7 acme 链外）。已纳入自动分发：node7 `apikv-cert-distribute` → `apikv-pg-cert-sync` → node3 `apikv-pg-cert-apply`（幂等/备份/重载）。PG 证书与边缘同一张，由 Gatus `public-edge_casdoor` + `casdoor-pg-cert-expiry` 两探针外部监控（12-14 补，见可观测性段）。
- WAF 从 403 变 200 + detector `T1K invalid tag`：多为长运行连接劣化；先比对插件 37 文件 SHA256/镜像 digest/PoolSize=8 排除迁移差异，再 `docker restart traefik` 恢复。`cscli bouncers delete "name@IP"` 会连带删同名活跃实例；`name@IP` 孪生记录正常别清。`crowdsec.apikv.com` 名单外 9B Forbidden 正常。
- **某台主机突然连不上边缘 / newt 掉线，先查 `nft -j list table ip crowdsec`**（12-23 事故：6 台 bouncer 的 nft 元素残留，LAPI 决策已过期；`iptables -L`、`cscli decisions list`、ufw 全查不到，tcpdump 能看见 SYN-ACK 却连不上 = netfilter 本机丢包）。已落地 `components/crowdsec-reconcile/`（6 台 systemd timer `*-*-* 0/3:00:00`，OTLP 推 8 指标）+ Gatus 4 端点（`crowdsec-nft-reconcile` / `-edge-not-blocked` / `-autofix-review` / `-reconcile-heartbeat`，查 VM 用 `last_over_time[5h]`、心跳 `[10h]`）。根治 fail-static：bouncer 改 `set-only: true`，链/规则由 `crowdsec-nft-rules.nft` 托管，drop 前 `ip saddr 106.55.46.23 accept`（同 hook 独立高优先级 base chain 的 accept 不短路后序 drop；managed 退出删整表，切换须 stop→等退出→nft -f→start；set-only 用单个 `crowdsec-blacklists`）。坑：`OnCalendar=*:0/3` 是每 3 **分钟**；`autofix_elements` 是 gauge 单次值别 `increase()`；`or vector(0)` 恒非空要用 `absent()`。
- ⚠️ `host` 字段必须 == HOST_LABEL（incidents.json / notifications.json），否则 notify.py ValueError → service status=2。
- Mac LaunchAgent `com.fosrl.newt`（siteId 21）：用 `launchctl print gui/501/com.fosrl.newt` 看 state=running；`launchctl unload` 后本会话无法重新注册，别为改 plist 而 unload。Cilium operator 重启后新 HTTPRoute 不编程，重启 operator 恢复。

## 可观测性
- 基线报告 §7 权威。现 17 文件/19 组/119 条（104 alerting+15 recording）；**无 node_exporter / kube-state-metrics**，主机用 OTel `system_*`，K8s 用 `k8s_*`（下划线 label），控制面进程靠 components/control-plane-metrics 抓 127.0.0.1。
- 2026-12-14 新增 `control-plane-early-warning.yml` 5 条（内存>0.90、kube-system 重启、apiserver 5xx/504、etcd WAL fsync p99>100ms）；用户常给的 `node_memory_MemAvailable_*` / `kube_pod_container_status_restarts_total` 在本集群**不存在**，勿照抄。
- OTel 改名坑：`dragonfly_uptime_in_seconds`→`_total`；`elasticsearch_cluster_health_status` 按 color label 取 1；ecommerce RPC 指标已改 HTTP 5xx，`unless on ()` 必须包整个 OR 守卫。
- Gatus（ops/gatus v5.36.0，合成监控）：ConfigMap `gatus-config` 两 key `config.yaml`+`endpoints.yaml`，挂 `/config`；⚠️ 不自动 watch ConfigMap，apply 后须 `rollout restart deploy/gatus`。状态 API `/api/v1/endpoints/statuses`（**不是** `/api/v1/endpoints`，后者 404），key 格式 `group_name` 下划线（如 `public-edge_casdoor`）；distroless 无 sh/tar，kubectl cp/exec 取不了历史库，要从 k1 用 Pod IP:8080 直连查。body 字符串断言 `[BODY].status == ok` 不加引号（官方语法）。12-14 有 `public-edge_casdoor` + `casdoor-pg-cert-expiry` 两探针盯 casdoor 健康与 PG 证书（同一张 *.apikv.com，探域名即探 PG），证书阈值 `>720h` 提前 30 天预警。deploy/gatus 有 `limits.cpu=200m`+`limits.memory=192Mi`+requests cpu25m/mem48Mi（12-14 补的 cpu limit，此前 rollout 报策略告警）。
- `gatus.apikv.com`（12-14 打通）：Pangolin resourceId=95、sso=true（policy 84，匿名 401 是 SSO 拦、非故障）、`tlsServerName`/`setHostHeader=status.dev.test`（**关键**：集群 HTTPRoute `ops/gatus` hostname 只认 status.dev.test，gatus.apikv.com/gatus.dev.test 打 Gateway 10.10.31.240:443 均 404），target siteId=11→10.10.31.240:443 https。Gatus web 本身无鉴权，公网安全全靠 Pangolin SSO，**勿关 resource 95 的 sso**。Pangolin 管理 API 用法见相邻 docker-deploy 仓 `pangolin/reconcile-k8s-dev-resources.sh`（登录 `POST /api/v1/auth/login` + 固定头 `X-CSRF-Token: x-csrf-protection` + cookie jar；建资源 `PUT /org/main/resource`；配 `POST /resource/$rid`；target `PUT /resource/$rid/target`）。db 备份容器内 `/app/config/db/db.sqlite.bak-before-gatus-20261214`。
- 2026-12-23 ops-portal 值班指标补全：集群 Secret `opentelemetry/otlp-public-auth`（真相源 k1 creds）11-25 轮换后云主机 `/etc/otelcol/otelcol.env` 仍持旧 token → OTLP 401 全量丢弃、node1–node6 值班指标断 28 天（`otelcol` active 假健康）；已同步 token 并重启，node1 恢复 otelcol，node7 补入 `hosts.json` + 部署 otelcol + apply `host-recording.yml`，10 台主机 4 信号全通过 `verify-host-metrics.py`。node1 根盘 91% 且 watchdog 退役停用，磁盘告警归属改 `vmalert`；改 `disk_alert_owner` 后须删 VM 旧标签 `host:expected_info` series 才能过 parity。经验见 `context/project/kubernetes/observability/experience/otlp-public-token-rotation.md`。
- 门禁：`bash scripts/verify-context.sh` + `bash harness/bin/harness canary`；改门禁先读 implemented/2026-12-08-harness-adaptation.md。macOS bash 3.2 跑不了 `components/*/install.sh`（需≥4.2，本机无 brew bash），按脚本同构路径手工 apply。
- 2026-12-23 CNPG CA 轮换闭环：CNPG `pg-main` CA 90 天自动轮换（下次约 2027-03-13），探针 `postgresql/pg-ca-watch`（23h 全量比对 5 Secret + Config Center prod 10 服务）与期二 `pg-ca-autosync`（四闸门含新 CA 剩余 >20 天）；4 条 `pg-main-ca-*` Gatus 端点直查 VM 统一发 ntfy，vmalert 无重叠规则。坑：① CNPG 轮换后 harvest 需重跑且必须 `--env prod` + `config-center-operator-prod:token`；② Config Center 存 `ca_pem: |-`，正则须支持 `\|[-+]?`；③ 替换 PEM 严格只处理第一个证书块，否则会误伤 `config.yaml` 里的 redis CA；④ PromQL 表达「无异常」须用 `absent(max_over_time(...))`，`(...) or vector(0)` 恒非空；⑤ VM `/api/v1/import/prometheus` 有约 30–60s 可见延迟，`delete_series` 只能整条 series 删（不支持时间范围）。详见 `PG-CA-ROTATION-REMEDIATION-PLAN-2026-12-23.html` 与 `context/project/kubernetes/postgres/experience/cnpg-ca-rotation-stale-ca.md`。

## 任务文档生命周期（强制）
进度只写 `TODO.md`；`tasks/*.md` 用 `Status:` 头不放复选框。收尾五件事：计划文档勾验收+完成自检带证据 → 关联文档同步 → tasks 索引 → 当日日志 append → 两个门禁退出码 0。

## 可观测性工程证据治理（强制，R7-03.1 事故教训）
- 目录 `可观测性系统工程增强/` 曾因**多 Agent 并发写同一证据目录**导致 EV ID 重复、文件被覆盖、manifest 失效（R7-03：EV-R7-011..014 被两批采集复用，第一批原始字节永久不可恢复）。铁律：①同一证据目录同一时间仅一个写入者；②每任务启动前分配唯一 EV ID 区间（EV-R7-023 起留给 R7-04）；③独立脚本+独立临时文件前缀；④证据写完再串行追加账本；⑤已登记 EV 文件禁止覆盖（覆盖=不可恢复）；⑥完成即建不可变哈希快照；⑦并行 Agent 只读写彼此独立目录。
- canonical 判据：`evidence-ledger.jsonl` append-only，canonical=每 ID 最新条目（由 EV-R7-021 声明），哈希校验只对 canonical；重复记录报告不静默丢弃；**不以 mtime 单独定 canonical**，要内容比对交叉确认。核验脚本 `tools/r7_03_1_integrity_check.py`（只读）。收口产物 `r7-03-1-{evidence-integrity-report.md,duplicate-evidence-matrix.csv,canonical-evidence-map.json,hash-manifest.txt}`。
- 权威链：`r7-03-consolidated-report.md` + `r7-consolidated-hash-manifest.txt`（103 行账本 SHA `47d4e0d6…`）。历史 `r7-03-hash-manifest.txt` 标 `PARTIAL_CONCURRENT_WRITE` 且两哈希 STALE——保留不删、不把 PARTIAL 改 PASS。R7-03.1 结论 DONE(带历史限制)，具备 R7-04 证据基础但不等于授权。

## 待决策
- `context/decisions/proposed/2026-12-14-control-plane-ha-deferred.md`：P2 先做 API 层冗余，完整 stacked-etcd 三节点择窗口；`2026-12-12-etcd-dedicated-disk-deferred.md`：etcd SSD 搁置。

## 文档索引
APPARMOR-SIGNAL-RUNBOOK.md｜EDGE-MIGRATION-2026-11-12.md｜IO-STORM-BASELINE-2026-12-12.md｜NODE7-SECURITY-HARDENING-RUNBOOK.md｜OBSERVABILITY-COVERAGE-BASELINE-2026-11-25.md｜OBSERVABILITY-INTEGRATION.md｜UPGRADE-RECORD-2026-11-10.md｜PANGOLIN-EDGE-RETROSPECTIVE-2026-11-10.md｜components/host-watchdog/README.md｜components/newt/README.md + WINDOWS-CLIENT-RUNBOOK.md
