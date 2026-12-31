---
name: 2026-12-31-local-config-source-of-truth
layer: decisions
status: implemented
description: 本地配置文件是线上配置唯一真相源（local-first），改线上先改本地再 apply，由 LIVE-DRIFT 门禁比对 Helm 实配与本地 values
---

# 决策：本地配置是线上配置的唯一真相源

## 问题

本机有 kubectl / helm 能直达远端集群，Agent 与人都可以直接改线上。2026-12-31 出现两次
「只改线上、不落本地」：vector 用 `helm upgrade --set` 临时覆盖 image/tolerations 并留在线上；
ecommerce/palcommerce 的 CiliumNetworkPolicy 直接 `kubectl apply` 进集群而仓库无记录。
本地文件因此不再描述线上真实状态：下一次有人按本地文件 apply 会把线上改动冲掉，
或者线上改动在下一次重建/升级时静默丢失。用户的习惯是「以本地对应的配置文件为主」：
修改线上配置必须先改本地配置文件，再应用它。

## 决策

- **规则（AGENTS.md 硬规则 8）**：线上配置以仓库本地配置文件为唯一真相源。改线上先改本地并审阅
  diff，再用仓库脚本或本地文件 apply；禁止 `kubectl edit/patch/set`、`helm upgrade --set`
  只改线上不回写。线上改动若成立，当天回写本地；应急直改在 `TODO.md` 登记回写项。
- **门禁（适配层 `LIVE-DRIFT`，`harness/adapters/live-drift.sh`）**：遍历 `components/*/component.env`
  声明了 `HELM_CHART` 且集群里存在的 release，把 `helm get values -o json` 与本地
  `values.yaml` 按 `render_tpl` 同规则渲染后的字典严格比对，不等即红；存量漂移进
  `baselines/live-drift.baseline.txt`（反向棘轮）；`HARNESS_LIVE_DRIFT=auto` 在 helm 缺失或
  集群不可达时跳过（CI 无 kubeconfig），`required` 不可达即红，`off` 仅供 canary 隔离。
- **回写既有漂移**：vector / kyverno / external-secrets / tetragon 的线上实配回写本地 values；
  `opentelemetry(-node)` 因 install.sh 用 `-f "$dyn"` 动态拼值进跳过名单；openbao（release
  记录仍是迁移前 file 配置）与 spegel（本地钉 nodePort、release 丢键）留基线待维护窗口。
- **canary**：`run_gate` 强制 `HARNESS_LIVE_DRIFT=off` 隔离真实集群；
  `check_live_drift_fixture` 用假 helm 证明正反样本（一致放行、多键判红、基线放行/棘轮、不可达分支）。

## 考虑过的替代方案

- **只写进记忆/AGENTS.md 软规则** — 记忆不是常驻进程，改线上时没人校验，当天两次违规已证明。
- **全量线上-本地 diff（所有 Kind/CRD/ConfigMap）** — 仓库不是 GitOps 镜像，业务对象的来源在
  其他仓（如 ecommerce 仓的 `helm/files/zero-trust.yaml`），全量比对会恒红；先做可机械
  映射的 Helm values，其余需逐对象登记本地映射后再扩。
- **拦截命令的 wrapper（所有 apply 走封装脚本）** — 无法阻止直接调 kubectl/helm，且不解决
  已经发生的漂移；事后对账（本门禁）才可验证。
- **把漂移全部登记基线不修** — 基线是存量欠债不是白名单；能回写的 4 个组件已回写，只留
  openbao/spegel 两条有明确维护窗口的。

## 后果

- 新增 Helm 组件若在 install.sh 里用 `-f`/`--set` 动态值，必须同步进
  `HARNESS_LIVE_DRIFT_SKIP` 或在本地 values 显式写同字段，否则门禁恒红。
- 门禁不覆盖 chart 版本漂移（install.sh `--version` 与线上 `helm list`）与非 Helm 对象；
  这些仍是待办债，不宣称已覆盖。
- 把 ecommerce 仓 CNP 的线上改动补回其本地 `helm/files/zero-trust.yaml` 属另一仓库的同类动作，
  未在本决策范围内执行。
