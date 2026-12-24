---
name: otlp-public-token-rotation
layer: project/kubernetes/observability
module: observability
description: 集群 otlp-public-auth 轮换后云主机 OTel 全量 401 与值班面板指标缺失
---

# 集群 OTLP token 轮换后云主机值班指标全断

## 症状

`https://grafana.apikv.com/d/ops-portal` 的 CPU 忙碌率 / I/O 等待 / 内存使用率 / 根分区使用率中，node1–node6 全部显示「指标缺失」，覆盖表显示「部分指标缺失」，原始上报距今「从未上报 / 无数据」；vmalert 报 `HostMetricsPipelineMissing{host_kind="cloud"}`。k1/k2/k3 正常。

## 关键陷阱

集群 Secret `opentelemetry/otlp-public-auth` 的 token 真相源是 k1 `/var/lib/k8s-installer/creds/otlp-public-token`（`components/opentelemetry/install.sh` 的 `get_cred`）。2026-11-25 09:05 回滚 otel Helm chart 时该 Secret 被重新 apply 成新 token，而云主机 `/etc/otelcol/otelcol.env` 仍是 2026-09-29 写入的旧 token，导致 `https://otlp-dev.apikv.com/v1/{metrics,logs}` 持续 401（`provided authorization does not match expected scheme or token`）。永久错误不重试、直接丢弃，云主机指标从 11-25 09:08 起全断，但 `systemctl is-active otelcol` 仍为 active。

**判据**：`journalctl -u otelcol | grep 'HTTP Status Code 401'`；比对 `kubectl -n opentelemetry get secret otlp-public-auth -o jsonpath='{.data.token}' | base64 -d | sha256sum` 与各机 `/etc/otelcol/otelcol.env` 中 token 值（注意 env 文件带换行，hash 要用同一口径）。只看进程存活会误判为健康。

## 处理

1. 从集群 Secret 现取 token，覆盖各云主机 `/etc/otelcol/otelcol.env`（0600 root:root），逐台 `systemctl restart otelcol`；标准入口是 `make host-otel CONFIRM=yes`（Ansible 角色 `hosts/observability/roles/host_otel/tasks/main.yml` 的 `token env file` 任务）。本机无 Ansible/Docker 时按同构路径手工同步。
2. 新边缘主机 node7 需先加入 `hosts/observability/hosts.json`，再 `make host-metrics-generate` 生成 `inventory.generated.json` 与 `components/vmalert/rules/host-recording.yml`，部署采集器并 apply 规则；否则 `host:expected_info` 不含它，面板不会出现。
3. 验收不能只看进程：`python3 components/vmalert/verify-host-metrics.py`（四信号 freshness + 原始/记录 parity）、`make host-metrics-check`，并核对 `ALERTS{alertstate="firing"}` 中 `HostMetricsPipelineMissing` 消失。
4. 若修改 `disk_alert_owner`（如 node1 退役后 watchdog 停用、磁盘告警改归 vmalert），旧 `host:expected_info` 带旧标签 series 在 VM 5 分钟 staleness 窗口内仍会被查询命中导致 raw/record parity 失败；用 VM `/api/v1/admin/tsdb/delete_series` 精确删除旧标签序列即可（整条 series 删除，新标签会继续写入）。

## 证据

- [metric] `host:signal_present{host_kind="cloud"}` 在 2026-12-23 13:30 全为 0，同步后 10 台主机 4×10 全为 1。
- [log] node2/node3 `journalctl -u otelcol` 401 `not retryable error ... Dropping data`。
- [command] `python3 components/vmalert/verify-host-metrics.py` PASS 10 台主机、15 条记录规则。
