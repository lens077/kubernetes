---
name: middleware-migration-alert-drift
layer: project/kubernetes/observability
module: observability
description: 集群组件迁移/删工作负载后告警配置未同步：Pod SD 抓取、absent 守卫、host-watchdog 清单与旧仓库副本 apply 的连环误报
---

# 组件迁移后告警配置漂移：监控面板绿着，NTFY/Alertmanager 在报「指标缺失」

## 症状

2026-12-31 04:20–04:40 集群中间件分散迁移（Dragonfly→node1、VL/Pyroscope→node1、
VM/Grafana/Alertmanager/VictoriaTraces→node3、Kafka/Connect/ES→node5、MinIO→node6）之后：

- Alertmanager 持续 firing 19 条：`AlertmanagerMetricsMissing`、`DragonflyMetricsMissing`、
  `ElasticsearchMetricsMissing`、`CDCConnectMetricsMissing`、`VictoriaLogsMetricsMissing`、
  `VictoriaLogsIngestionStalled`(critical)、`VictoriaTracesMetricsMissing`、
  `VictoriaTracesIngestionStalled`(critical)、`CloudHostContainerInventoryLost{host_name="node4"}`，
  以及一串 `AlertFiringTooLong`；
- Gatus `victoriatraces-span-ingestion` 变红（VM 里查不到 `vt_bytes_ingested_total`）；
- 更早（12-12 边缘迁 node7、12-14 删 node3 边缘容器、12-26 清 node3 Pangolin db 后）ntfy 一直收到
  node3 host-watchdog 的 `[故障][关注] crowdsec · node3` / `pangolin` / `safeline-*` 与
  `Pangolin数据库 · node3`（每条退避重发到 reminder_index=22）。

## 关键陷阱

1. **Service 静态 Endpoints 还在，但 OTel 还在用 Pod SD**：迁移只保留了 Service 名与静态
   Endpoints，OTel collector 的 `prometheus/middleware`、`prometheus/victoria` 和 alertmanager
   job 都用 `kubernetes_sd_configs: role: pod` 发现 Pod，Pod 删除后抓取目标直接归零。
   受影响：`alertmanager`、`dragonfly`、`victorialogs`、`victoriatraces`。
2. **`absent()` 守卫把「抓不到」变成永久红**：这些组件的告警规则本身没错，数据源不在了就会
   永久 firing；不是简单把规则删掉，能抓到指标的要改静态目标恢复，不能抓到的（见 3）要下线规则并
   写清覆盖缺口。
3. **迁移顺手删掉了指标 exporter**：`elasticsearch-exporter` Deployment（ES 无原生 Prometheus
   端点）和 Strimzi 注入的 Kafka/Connect JMX exporter 随集群内工作负载删除，
   `kafka_connect_*`/`debezium_*`/`elasticsearch_*` 立即断源。修复后在 node5 补回：
   ES exporter 独立容器（host 网络 `:9114`，v1.11.0 digest，`--es.uri` 用 `ES_PASSWORD` 环境变量）+
   Connect 容器以 `KAFKA_OPTS` 启用 `jmx_prometheus_javaagent`（`:9404`，配置由仓库
   `connect-metrics-configmap.yaml` 下发生效），云防火墙只放行集群 egress `211.144.221.226/32`
   （规则 `obs-es-exporter-from-k123-20261231` / `obs-connect-jmx-from-k123-20261231`），
   OTel 静态抓 `115.159.84.100:9114/9404` 后 ES 4 条与 CDC JMX 4 条规则全部恢复。
   ES exporter 容器命令（node5，host 网络、密码走 `/opt/es-exporter/es-exporter.env` 0600）：
   `docker run -d --name elasticsearch-exporter --restart unless-stopped --network host --env-file /opt/es-exporter/es-exporter.env --entrypoint /bin/sh quay.io/prometheuscommunity/elasticsearch-exporter:v1.11.0@sha256:a056739b… -c 'exec /bin/elasticsearch_exporter --es.uri=http://elastic:$ES_PASSWORD@127.0.0.1:9200 --es.all --es.indices --es.clusterinfo.interval=1m --web.listen-address=:9114'`。
   坑：node5 Connect 迁移收尾删过 `/opt/kafka-connect/secrets`，但 `connect-distributed.properties`
   的 `FileConfigProvider.allowed.paths` 指向它 → 任何重启/重建都会 `ConfigException` 崩溃循环；
   必须保留空目录；且 bridge 网络必须 `-p 9404:9404` 发布端口，不能只靠容器内监听。
4. **host-watchdog 受管清单不随迁移走**：node3 `WATCH` 仍列 12 个已删边缘容器、`PANGOLIN_DB`
   指向 12-26 已删除的 db；`notify.py` 的「缺席不合成恢复」语义让旧事件永久滞留并按退避重发，
   只要不换清单+`retire-check.sh` 就不会停。`docker:crowdsec · node3` 就是这么来的。
5. **k1 `/root/kubernetes` 是历史独立副本**：本地仓 `components/vmalert/rules/` 已是 17 文件
   （含 `control-plane-early-warning.yml`、无 `ecommerce-ces-audit.yml`），k1 副本仍反向携带旧
   `ecommerce-ces-audit.yml` 且缺 `control-plane-early-warning.yml`；直接 k1 跑 install.sh 会把
   线上 ConfigMap 覆盖回旧集合。改规则后必须把本地真相源文件（rules、hosts.json、
   inventory.generated.json、build-host-recording.py）同步到 k1 再 apply。`build-host-recording.py --check`
   正是靠这条拦下过漂移。
6. **迁移残留的「历史窗口」误报**：`CloudHostContainerInventoryLost` 用
   `tlast_over_time(container_uptime_seconds[1d])`；node4 当天短暂跑过 dragonfly 后迁走，
   1 天内仍会判定「容器全消失」。确认该主机本就无容器后，用 VM `delete_series` 精确删
   `container_uptime_seconds{host_name="node4"}` 即可立即收敛（不清其他主机）。
7. **Alertmanager 迁 node3 后配置抄到旧版本**：node3 `/opt/obs/config/alertmanager.yml`
   `repeat_interval: 5m` 落后于仓库 10-22 的 15m 决策（会多出 3 倍 webhook 刷新）；已对齐 15m，
   仓库 values.yaml 的 receiver URL 同步为 node3 可达的 `http://106.55.46.23:30006/alerts`
   （node3 解析不了集群 Service DNS；云防火墙只放行 node3 源 IP，见当日拓扑记录）。

## 处理

1. `components/host-watchdog/hosts/node3.env` 改为 node3 现役 15 容器 + `newt.service`，
   `PANGOLIN_DB=""`；`CONFIRM=yes bash components/host-watchdog/install.sh node3`；
   `bash components/host-watchdog/retire-check.sh node3 docker:pangolin ... pangolin:5`（22 个旧 key）→
   手动跑 `/usr/local/bin/host-watchdog` `RC=0`、`incidents.json` 0 条、`verify.sh node3` 一致。
2. `components/opentelemetry/values.yaml`：alertmanager/dragonfly/victorialogs/victoriatraces 改
   `static_configs` 指静态 Service DNS（dragonfly 保留 https + insecure_skip_verify）；删除
   `prometheus/kafka` receiver 与 `elasticsearch-exporter` job；`install.sh` 的 metrics pipeline
   receivers 同步去掉 `prometheus/kafka`；k1 上 `bash components/opentelemetry/install.sh`（rev14），
   官方 `prometheus/kafka` 移除、4 个新静态 job 全部 up。
3. node5 补回指标源后恢复规则：`elasticsearch-exporter` 容器（node5 `:9114`）+ Connect JMX javaagent
   （node5 `:9404`，`/opt/kafka-connect/config/connect-metrics.yml` 来自仓库 ConfigMap），恢复
   `middleware-elasticsearch.yml` 与 `ecommerce-cdc.yml` 的 4 条 JMX 规则；同步全部 17 个 rules +
   `hosts.json` + `inventory.generated.json` + `build-host-recording.py` 到 k1 后
   `bash components/vmalert/install.sh`（rev31）；OTel 加回 `prometheus/kafka`（`kafka-connect-jmx`）与
   ES exporter 静态 job 后 `install.sh`（rev15）。线上 ConfigMap 17 文件与本地逐字节一致。
4. node3 alertmanager 备份 `alertmanager.yml.bak-20261231-repeat15m`，`repeat_interval: 5m → 15m`，
   `docker restart alertmanager`，`/-/healthy` OK。
5. 清理 node4 历史 `container_uptime_seconds` 序列，等待 5 分钟 lookback 过期后 Alertmanager 仅剩
   `Watchdog`；随后 node5 补回 ES exporter 与 Connect JMX 并恢复全部 8 条规则（见上），
   Gatus 恢复 40/41 绿（仅 `lyrapass-site` 404 与本迁移无关）；18:52 按用户要求删除失效的
   `lyrapass-site` 探针（node7 无该站点容器/路由，40 端点全绿）。

## 证据

- [command] `bash components/host-watchdog/verify.sh node3` → 一致/无僵尸；手动 `/usr/local/bin/host-watchdog` → `OK — 全部检查项正常` `RC=0`。
- [metric] 修复前 VM `absent(alertmanager_build_info)==1`、`absent(dragonfly_connected_clients)==1`、
  `absent(vl_bytes_ingested_total)==1`、`absent(vt_bytes_ingested_total)==1` 均为 1；修复后均为 0，
  `dragonfly_connected_clients` 15、`vl_bytes_ingested_total` 有值、`vt_bytes_ingested_total` 有值。
- [command] `kubectl -n observability get cm vmalert-rules` 17 keys == 仓库 `components/vmalert/rules/` 17 文件逐字节一致；vmalert `/api/v1/rules` 19 组，仅 `Watchdog` firing；VM 恢复 `elasticsearch_cluster_health_status`、`kafka_connect_connector_task_status`、`debezium_metrics_connected` 序列。
- [log] node3 `journalctl -u host-watchdog` 修复前每 5 分钟 13 条误报 + `notification_error error_type=OperationalError`；修复后 0 问题。
- [command] Alertmanager `curl http://127.0.0.1:9093/api/v2/alerts` 修复前 19 条 → 修复后仅 `Watchdog`；删除 `lyrapass-site` 后 Gatus 40 端点全绿。
- [command] `bash scripts/verify-context.sh` 16/16、`bash harness/bin/harness canary` 全过（见当日日志收尾记录）。
