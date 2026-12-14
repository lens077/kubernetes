---
name: 2026-09-11-openbao-credential-source
layer: decisions
status: implemented
description: 凭据真相源迁到 OpenBao + ESO，Config Center 声明优先、发现校验，放弃内网明文 bootstrap
---

# 决策：OpenBao 成为凭据真相源

## 问题

每次集群重建都要人肉重取各组件地址/凭据写进 Config Center 十份 `bootstrap.yaml`，
旧凭据散落在 git 历史与本地文件中，轮换无统一入口。

## 决策

- 组件在 `component.env` 声明契约（`PROVIDES/SVC/PORT/SCHEME/CRED_SECRET/CA_REF/VAULT_PATH`），
  集群外实例在 `components/_external/*` 同形声明。
- 凭据真相源是 OpenBao，路径按集群分 `k8s/<CLUSTER_NAME>/…`，由 ESO 物化。
- 地址策略 pre→Svc DNS、dev→`.dev.test` + CA，放弃「优先 HTTPRoute」。
- `harvest.py` 从 schema `$defs` 推导要填的块，只改映射路径，往返等价自检 + jsonschema 校验。

## 考虑过的替代方案

- **继续用 Config Center 明文 bootstrap** — 轮换要改十份文件，且历史泄露无法收敛。
- **Vault 在 VPS 的 ClusterSecretStore** — 死接线，已删除；改为「有 AppRole 凭据才建」。

## 后果

- 重装后顺序：`openbao-seed.sh` → `_external/apply.sh` → 组件 install.sh 切 ESO → `config-center-harvest.sh`。
- 轮换必须同步所有环境与消费方，否则「密码不一致」只是从提供方挪到消费方。
- 手顺见 `tools/config-center/README.md`。

