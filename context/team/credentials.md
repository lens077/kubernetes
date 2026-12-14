---
name: credentials
layer: team
description: OpenBao 真相源、ESO 物化与本地凭据文件边界
---

# 凭据边界

## 真相源

- 集群内凭据真相源是 **OpenBao**，路径 `k8s/<CLUSTER_NAME>/<组件>`，由 ESO 物化成 K8s Secret。
- 仓库只写**路径、变量名、主机名**；明文只存在于 OpenBao 与本地 gitignored 文件。
- 本地凭据：`creds/`（仅 `OFFLINE=1` 降级路径）、`~/.pangolin-admin.env`（面板）、
  `~/.silo-admin.env`（Scorpius 本地管理）、`~/.kube/config`。

## 轮换纪律

1. 先在 OpenBao 写新值 → ESO 物化 → 消费方滚动 → 最后才吊销旧值。
2. 同步所有环境（pre/dev）与各消费方；三方哈希核对（OpenBao = Secret = Config Center）。
3. 历史泄露的处置见 `TODO.md`「安全：历史凭据清理」——轮换是唯一彻底手段。

## 门禁边界

`SECRETS` 检查在 kit 里关闭（历史欠债会让门禁恒红），由仓库适配层 `secrets-current` 只拦**新增**
明文特征；历史扫描由 `.gitleaks.toml` 单独维护，不作为提交硬门禁。

