---
name: cnpg-ca-rotation-stale-ca
layer: project/kubernetes/postgres
module: postgres
description: CNPG 90 天 CA 自动轮换后硬编码旧 CA 的服务集体 TLS 失败
---

# CNPG 90 天 CA 自动轮换后硬编码旧 CA 的服务集体 TLS 失败

## 症状

2026-12-20 14:09Z 起 GitHub Actions「External dead-man probe」连续 10 次失败，唯一失败项是 `config-api.apikv.com/healthz` 返回 503（期望 200），并自动打开 issue #4。集群内 `config-center`、`gorse-master`、`virgo-auth` 以及 10 个 ecommerce 服务先后 CrashLoopBackOff。

## 根因

CNPG `pg-main` 于 2026-12-13 自动轮换 CA 与 server 证书（新 CA 有效期 12-13 ~ 次年 03-13），旧 CA 于 2026-12-20 13:13:42Z 到期。`components/postgres/component.env` 已写明 `CA_REF=secret:postgresql/pg-main-ca:ca.crt # 90 天自动续期, harvest 需重跑`，但轮换后未重跑 harvest，导致两类消费方仍嵌着旧 CA：

1. 5 个 Secret 硬编码旧 PEM：`config-center/config-center-bootstrap`（`config.yaml` 的 `data.database.postgres.tls.ca_pem`）、`ecommerce/ecommerce-db-migrate` 与 `-prod`（`ca.crt`）、`gorse/gorse-ca`（`pg-ca.crt`）、`virgo/virgo-pg-ca`（`ca.crt`）。
2. Config Center `prod` 环境 10 个服务的 `bootstrap.yaml` 中 `data.database.postgres.tls.ca_pem`。

## 关键陷阱

- 表象是公网 503 与 `connection refused`：config-center 自身连 PG 报 `x509: certificate signed by unknown authority` 起不来，依赖它的 gateway/inventory/user 才报 `dial tcp 10.107.73.131:30010: connect: connection refused`，不要只修下游。
- `ecommerce-config-source-prod` 只是指向 Config Center 的指针（`environment: prod`），不含 CA；真实配置在 Config Center 数据库里。harvest 默认 `--env pre`，**必须显式 `--env prod`** 才能修业务配置。
- operator token 按 environment 收窄：prod 用 `config-center/config-center-operator-prod:token`，pre 用 `config-center-operator-pre`。
- macOS 自带 bash 3.2 跑不了 `tools/config-center-harvest.sh`，需在 k1（bash 5.3）上执行。

## 处理

1. 以 `kubectl -n postgresql get secret pg-main-ca -o jsonpath='{.data.ca\.crt}'` 为准，替换 5 个 Secret 中的旧 PEM（保留 `config.yaml` 注释与其余字段，不动 redis 的 `my-global-root-ca`），重启 `config-center`、`gorse-master`、`virgo-auth`。
2. k1 上执行 `ADMIN_TOKEN_SECRET=config-center/config-center-operator-prod:token bash tools/config-center-harvest.sh --env prod`，写回 10 个服务 bootstrap.yaml 并滚动。
3. 核验：集群 Secret/ConfigMap 旧 CA 指纹扫描为 0；`--env pre` / `--env prod` dry-run 均无差异；5 个公网端点恢复预期；`gh workflow run "External dead-man probe" --repo lens077/kubernetes` 成功且 issue #4 自动关闭。

## 已落地的监控与自动同步（2026-12-23）

- 探针 `components/postgres/manifests/pg-ca-watch/probe.py` + CronJob `0 */23 * * *`（22h 门闩保证实际 23h 全量比对，心跳每次照推）读 CNPG `status.certificates.expirations.pg-main-ca` 与 15 处消费方指纹，推 4 条指标到 VictoriaMetrics。
- `components/gatus/endpoints.yaml` 的 `observability-pipeline` 组追加 4 条直查 VM `/api/v1/query` 的自定义 HTTP 端点（`pg-main-ca-expiry/drift/probe/autosync`），阈值判断写进 PromQL，由 Gatus `custom alerting` 直推 ntfy 统一告警；曾追加的 vmalert 6 条 `PGMainCA*` 规则已撤回以避免双发。
- 期二 `autosync.py` 四道闸门：存在漂移、连续 2 轮（跨度 ≥20h）、**新 CA 剩余 > 20 天**、CNPG 健康；通过则备份并同步 5 Secret + 10 个 Config Center prod 键、滚动 13 个 Deployment，失败反向回滚。
- 人工幂等脚本 `tools/pg-ca-sync.sh`；完整预案与执行记录见 `PG-CA-ROTATION-REMEDIATION-PLAN-2026-12-23.html`。

## 故障注入演练与模式性教训（2026-12-23）

- 演练覆盖：旧 CA → 探针 `drift_count=1` + Gatus TRIGGERED ntfy；正确 CA → RESOLVED；期二自动同步修复；20 天闸门拦截；业务侧 `virgo-auth` 的 `x509: certificate signed by unknown authority` 与恢复。
- **模式性教训 1（「替换第一个不匹配的块」陷阱）**：`config.yaml` 含 PG CA 与 redis CA 两个 PEM 块。若写成「替换第一个指纹 != 期望 CA 的块」，PG CA 已正确时会继续扫描并覆盖 redis CA。必须严格只判断/替换**第一个**块，后续块一律原样保留。
- **模式性教训 2（PromQL `or vector(0)` 恒非空陷阱）**：`(max_over_time(...) or vector(0)) == 0` 中 `or` 两侧标签集不同会同时保留 `vector(0)`，使 Gatus 的 `len(result) > 0` 恒真。表达「无异常记录」应使用 `absent(max_over_time(...))`。

## 证据

- [log] GitHub Actions run `51164992575` 失败日志 `config-api: 503 expected 200`；run `51218516411` success，issue #4 自动关闭
- [kubectl] 手动 Job `pg-ca-watch-manual` 全量比对 `drift_count: 0, remaining_days: 80.5`；`pg-ca-autosync-manual` 输出 `[autosync] skip: no drift`；Gatus `/api/v1/endpoints/statuses` 4 条 `pg-main-ca-*` 端点全绿、vmalert `/api/v1/rules` 中 `PGMainCA*` 为 0
- [log] 故障注入演练：Gatus `pg-main-ca-drift` TRIGGERED/RESOLVED、`pg-main-ca-autosync` TRIGGERED；`virgo-auth` 新 Pod `x509: certificate signed by unknown authority` 并随 CA 恢复转 Running
- [kubectl] `pg-main-ca/ca.crt` 与 `pg-main-server/tls.crt` 有效期，`openssl verify -CAfile pg-ca-new.crt -verify_hostname pg-main-rw` OK
- [code] `components/postgres/component.env` 的 `CA_REF` 注释；`tools/config-center/mapping.yaml` 的 `postgres.tls.ca_pem`
