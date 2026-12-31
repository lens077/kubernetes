# 本仓 harness 适配说明

基于 ecommerce 的 `harness-kit` 0.3.4，按 kubernetes 集群仓的实际约束裁剪。
决策与理由见 `context/decisions/implemented/2026-12-08-harness-adaptation.md`。

## 入口

- 全量门禁：`bash scripts/verify-context.sh`
- 快检：`bash scripts/verify-context.sh fast`（含 LIVE-DRIFT；离线/无 helm 时 auto 跳过）
- 门禁元评测：`bash harness/bin/harness canary`
- 配置自检：`bash harness/bin/harness doctor`

`harness/bin/harness` 在 ecommerce 的工作区被宿主 safe-delete 移除（git 里仍在），
本仓从 git 恢复；缺少它 canary 会整个跑不起来（已踩过，见
`context/project/kubernetes/tooling/experience/harness-entry-missing-from-worktree.md`）。

## 与 ecommerce 配置的差异

| 项 | ecommerce | 本仓 | 理由 |
|---|---|---|---|
| `PUBLIC-IP` | 启用 | 关闭 | 节点 IP 是拓扑事实（`context/team/topology.md`），不是泄露 |
| `SECRETS` | kit 全历史 fail-closed | 关闭 kit 版，适配层 `secrets-current` 只拦新增 | 86 处历史泄露已在 TODO 登记，全历史扫描会恒红 |
| `HARNESS_DOC_ROOTS` | `AGENTS.md README.md STACK.md TODO.md context docs` | 换成本仓的文件集 + `tasks/` | 本仓无 STACK.md，长期计划在 `tasks/` |
| `HARNESS_PROGRESS_FILE` | `TODO.md` | `TODO.md` | 一致；`tasks/` 用状态头而非复选框 |
| `HARNESS_SELFCHECK_GLOBS` | `.scratch/*/issues/*.md` | `tasks/*.md` | 本仓任务单在 `tasks/` |
| `HARNESS_CANARY_EXTERNAL` | 空 | 文档引用的顶层目录 | 宿主工作区有大量未提交/已跟踪删除，canary 需补存在性锚点 |

## canary 的宿主适配

本仓宿主对部分文件（如 `components/gorse/chart/config/config.toml.tpl` 的明文口令样例）
有敏感读裁决，`cp -R` / `os.walk` 复制会触发 `SANDBOX PERMISSION DENIED`。
因此 `harness/canary/run.sh` 做了三处显式裁剪：

1. `mirror_tracked` 跳过：门禁用不到全量源码树，只需扫描根 + 引用路径占位。
2. `copy_external` 只建空目录/空文件占位（DEAD-LINK / PATH-REF 只判存在性，不读内容）。
3. `check_template_mirror` / `check_external_paths` 两个 selfcheck 显式跳过并打印原因
   （它们断言的是标准 kit 行为，与本仓裁剪冲突）。

这些裁剪在 `canary/run.sh` 里逐处写了注释（触发它的具体事故）。**不要把 kit 升级当成覆盖这些改动**——
升级后要重新应用，并跑 `canary` 确认 21 个探针仍全过。

## 探针适配

以下探针按本仓配置重写（kit 原版假设 ecommerce 的默认路径）：

- `PROGRESS-SRC.sh`：写到 `docs/harness/skills.md`（本仓 skill 登记表）。
- `DOC-SYNC.sh`：写到 `context/team/`（本仓扫描根）。
- `SELFCHECK.sh`：写 `tasks/*.md`，用本仓的 `Status: \`done\`` 格式；注错用**普通列表**条目
  （本仓 `tasks/` 按决策不放复选框）。
- `SKILL-REF.sh`：环境变量优先（selfcheck 用），未传时从沙箱 `harness.config.sh` 读路径。

## 本仓对 kit 检查判定的改动

- **SELFCHECK 接受普通列表条目（2026-12-24）**：`checks/85-selfcheck.sh` 的条目匹配从
  `^- \[[ xX]\] ` 放宽为 `^- (\[[ xX]\] )?`。
  **触发事故**：决策 `context/decisions/proposed/2026-12-08-tasks-status-over-checkbox.md` 与
  `harness.config.sh` 的 SELFCHECK 注释都要求 `tasks/` 用 `Status:` 状态头 + **普通列表**、
  不放复选框（`PROGRESS-SRC` 会拦 `tasks/` 里任何 `- [ ]`），但 kit 这条只认 `- [x]` ——
  两条判定互斥，标 `done` 的计划怎么写都违规。上一份 `tasks/host-metrics-unification.md`
  只能把 7 个复选框塞进 `baselines/progress.baseline.txt` 绕开，把「只记存量」的反向棘轮当成白名单用。
  改动同时补了 `canary/run.sh` 的 `check_selfcheck_item_forms` 回归（带证据的普通条目放行、
  同写法缺 `—— 证据` 仍红）与 `positives/SELFCHECK.sh`（原来写 `Status: done`，
  命不中本仓的正则 `^> \*\*Status\*\*: *\`done\``，整篇被跳过、恒绿没测到判定）。
  **升级 kit 后要重新应用这两处，并跑 canary。**

## 适配层检查：LIVE-DRIFT（线上配置漂移）

- **触发事故（2026-12-31）**：本地有 kubectl/helm 能直达远端集群，当天出现「只改线上、不落本地」——
  vector 用 `helm upgrade --set` 临时覆盖 image/tolerations、CiliumNetworkPolicy 只 apply 进集群；
  本地文件还停在旧值，下一次按本地 apply 会把线上改动冲掉，仓库也描述不出线上真实状态。
  用户约定：**本地对应的配置文件是唯一真相源；改线上必须先改本地配置文件，再应用它**（AGENTS.md 硬规则 8）。
- **验什么**（`harness/adapters/live-drift.sh`，tag `LIVE-DRIFT`，全量与 pre-commit 快检都跑：`# fast: 1`，集群可达时约 3–5s）：
  遍历 `components/*/component.env` 里声明了 `HELM_CHART` 的组件；集群存在同 ns/name 的 Helm
  release 时，`helm get values -o json`（user-supplied values）必须与本地
  `components/<组件>/values.yaml` 经 `render_tpl` 同规则（`${VAR}` 由
  `HARNESS_LIVE_DRIFT_CONFIG_ENV` + `component.env` 替换）渲染后的字典**严格相等**（bool/int 区分）。
- **配置**：`HARNESS_LIVE_DRIFT`（`auto` 默认：helm 不存在/集群不可达跳过——CI 无 kubeconfig；`required`：
  不可达即红；`off`：跳过）、`HARNESS_LIVE_DRIFT_CONFIG_ENV`（`bootstrap/config.hosting.env`）、
  `HARNESS_LIVE_DRIFT_SKIP`（`opentelemetry opentelemetry-node`：install.sh 会 `-f "$dyn"` 按集群已装
  后端动态拼值，无法与 values.yaml 逐字比）、`HARNESS_LIVE_DRIFT_BASELINE`
  （`baselines/live-drift.baseline.txt`，存量漂移，反向棘轮：漂移消除后必须删行）。
- **失败意味着**：线上 Helm 实配被绕过本地文件改过（或本地改了没 apply）。修法二选一：
  把线上改动回写本地 values.yaml 并审阅（线上即目标态），或本地本来就对就重跑
  `bash components/<x>/install.sh` 让线上对齐本地；**不要**把新增漂移登记进基线。
- **边界**：只覆盖仓库声明 `HELM_CHART` 的 Helm release 的 values。**不比对** chart 版本（install.sh
  的 `--version` 与线上 `helm list` 的漂移是另一类债），也不比对集群内非 Helm 对象
  （ConfigMap/CRD/CNP 等，来源可能不在本仓，需要逐对象登记本地映射后再扩展）；
  `spegel` 的 `nodePort` 与 `openbao` 的 migration 后 release 记录是存量漂移，见基线注释。
- **canary**：`canary/run.sh` 的 `run_gate` 强制注入 `HARNESS_LIVE_DRIFT=off` 与真实集群隔离；
  判定本身由 `check_live_drift_fixture` 用假 `helm` 垫片正反验证（渲染一致放行、线上多键判红、
  基线放行、基线棘轮、不可达 auto/required 与 off 分支）。
- **常见误配**：`harness.config.sh` 里必须写 `${HARNESS_LIVE_DRIFT:-auto}` 而不是裸 `auto`，
  否则 canary 注入的 `off` 会被配置文件覆盖、沙箱连到真实集群；`install.sh` 新增 `-f`/`--set`
  动态值的组件要进 `HARNESS_LIVE_DRIFT_SKIP` 或在本地 values 里显式出现同样字段，别让它变恒红。

## 基线（反向棘轮）

- `baselines/progress.baseline.txt`：冻结 `tasks/host-metrics-unification.md` 的历史复选框。
- `baselines/pathref.baseline.txt`：冻结 `TODO.md` 等的历史失效路径引用。

修好后必须删行，否则 `BASELINE` 会红。不要调大基线来掩盖新增违规。

## hook 与 CI

- hook 脚本在 `harness/hooks/`（pre-commit 快检，pre-push 全量 + canary）。
  已于 2026-12-09 安装：`core.hooksPath=harness/hooks`（仓库级配置，不影响其他仓）。
  原先未设置、只有 git 自带 sample，无自定义 hook 被覆盖。实测：pre-commit 快检 3/3，
  pre-push 全量 + canary 21 探针全过。
  卸载：`git config --unset core.hooksPath`（只改配置，hook 文件保留）。
- GitHub：`context-gate.yml` 已接，PR 跑 doctor + check，push main / tag 跑 canary。
- GitLab：`harness/ci/gitlab-context-gate.k8s.yml` 是模板，合并进 `.gitlab-ci.yml` 后生效。
