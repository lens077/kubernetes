---
name: irreversible-actions
layer: team
description: 不可逆动作的授权边界与执行纪律
---

# 不可逆动作

## 需要授权

`git commit`、`git push`、分支合入、`kubectl apply/delete`、`helm` 装卸、
`bootstrap/` 安装阶段、凭据轮换、节点/隧道/防火墙变更、仓库外写入与删除。

## 授权规则

- 用户这轮明确要求做这件事，或明确放宽后续同类动作 → 算授权，**直接做**，不复述风险再问一遍。
- 「帮我实现 X」「修好这个 bug」不构成授权；授权不跨范围升级。
- 用户没要求、且会丢数据或影响线上的动作 → 先说明影响再做。
- subagent 永久不得执行其中任何一项。

## 备份纪律

- SQLite：`sqlite3.backup()` 一致性快照，不用文件拷贝。
- 退役组件：先改清单 → `install.sh` → `retire-check.sh`，顺序不能反。

