---
name: grafana-admin-credential-drift
layer: project/kubernetes/observability
module: observability
description: Grafana admin 口令本地降级凭据漂移与 13.4.1 四端真轮换顺序
---

# Grafana admin 凭据漂移与 13.4.1 真轮换

## 症状

升级 Grafana 13.4.1 后做登录验收，`/var/lib/k8s-installer/creds/grafana-admin` 登录返回 401
`password-auth.failed`，容易误判成「OpenBao Secret 与 DB 密码都不一致」。

## 关键陷阱

1. **漂移只在一端**：真相源 OpenBao `secret/k8s/hosting/grafana`（`admin-password`）→ ESO
   ExternalSecret `observability/grafana-admin` → Grafana DB 三者是一致的，集群 Secret 登录
   `/api/user` 返回 200；`verify-browser.cjs` / `verify-triage.cjs` 读的也是集群 Secret。
   真正过期的是 k1 本地降级文件 `/var/lib/k8s-installer/creds/grafana-admin`（旧随机值）。
   风险在于 `cred_via_eso` 不可用时 `install.sh` 降级 `get_cred` 会把错值写进 Secret，**扩大漂移**。
2. **`tools/rotate-credential.sh` 明确排除 grafana**：`openbao-seed.sh --rotate` 只允许
   `dragonfly/meilisearch/minio/redis`（每次启动从 Secret 读凭据的组件）；Grafana 只在首次初始化读
   Secret，之后口令存自己的库，改 OpenBao/Secret 不会改 DB 口令，必须手工分步做四端轮换。
3. **13.4.1 没有独立 `grafana-cli`**：CLI 已合入主二进制，重置口令的正确命令是
   `kubectl -n observability exec deploy/grafana -c grafana -- grafana cli admin reset-admin-password <new>`。
   直接执行 `grafana-cli` 报 `executable file not found in $PATH`（13.2.2 及更早：values.yaml 去掉
   `-distroless` 后缀是为了能 `exec sh`，不代表保留了独立 CLI 可执行文件）。
4. **`kubectl exec -i` 会吃掉 heredoc 脚本的 stdin**：在 `bash -s <<'EOF'` 里使用 `exec -i`
   （如 `bao kv put` 从 stdin 读 JSON），后续脚本行读不到 stdin 会静默提前结束（退出码 0）。
   只读 `bao kv get` 用不带 `-i` 的 exec，或把脚本先落盘再 `bash /tmp/xxx.sh` 执行。

## 处理

- **方案 A（零中断对齐，仅修复漂移）**：备份旧本地文件 → 用 ESO Secret 现值覆盖
  `/var/lib/k8s-installer/creds/grafana-admin`（0600）→ 比对 `cmp` + 浏览器验收。不改 DB/OpenBao，
  不失效现有会话。
- **方案 B（真轮换，先改 DB 再改真相源，窗口最短）**：
  1. 备份本地旧凭据；生成新强随机口令（如 `openssl rand -hex 24`）。
  2. `grafana cli admin reset-admin-password <new>` 改 DB（此时 ESO Secret 仍是旧值，但无运行组件
     持续消费该 Secret 连 DB，窗口无业务中断）。
  3. OpenBao root token 在 k1 `/var/lib/k8s-installer/creds/openbao-init`，用
     `kubectl -n openbao exec -i openbao-0 -- env BAO_TOKEN=... bao kv put -mount=secret k8s/hosting/grafana -`
     写新值（JSON 走 stdin，不进参数/日志）。
  4. `kubectl -n observability annotate externalsecret grafana-admin force-sync="$(date +%s)" --overwrite`
     触发 ESO 立即同步，轮询 Secret 值直到与新口令一致。
  5. 同步 k1 本地降级凭据。全程 `trap` 回滚：任一步失败把 DB + OpenBao + 本地文件恢复旧值。
- 验收：新口令与本地文件登录 200、旧口令 401，OpenBao/ESO/本地 `cmp` 全一致，
  `externalsecret Ready=True`，`node components/grafana/verify-browser.cjs --http-only`
  返回 `origin_check grafana.apikv.com HTTP 200` 与 `origin_check not-grafana.invalid HTTP 403`。

## 证据

- [command] 2026-12-26 轮换后：`NEW => HTTP=200`、`OLD => HTTP=401`、`LOCAL => HTTP=200`、
  `BAO_MATCH=OK` `ESO_MATCH=OK` `LOCAL_MATCH=OK`；ESO `secret synced`（force-sync 后 10s）。
- [command] `verify-browser.cjs --http-only`：`origin_check grafana.apikv.com HTTP 200`、
  `origin_check not-grafana.invalid HTTP 403`。
- [log] 首次尝试用 `grafana-cli` 报 `executable file not found in $PATH`，自动回滚后改用
  `grafana cli admin reset-admin-password` 成功，Grafana Pod 全程未滚动。
