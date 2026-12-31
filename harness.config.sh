#!/usr/bin/env bash
# harness.config.sh — kubernetes 集群仓的门禁配置（实现见 harness/，入口 scripts/verify-context.sh）。
#
# 适配 ecommerce 的 harness-kit 0.3.4 到本仓特性：
#   1. 本仓是集群安装器 + 组件库 + 边缘运维仓，不是电商业务仓；context/project 下是集群模块。
#   2. 公网 IP 是节点拓扑事实（node1–node6 / k1–k3 / node3 边缘 193.112.22.183），
#      与 ecommerce「仓库不得有公网 IP」前提相反，PUBLIC-IP 关闭。
#   3. 历史凭据泄露已在 TODO.md「安全：历史凭据清理」登记为未完成的处置项；
#      本仓已有 .gitleaks.toml 之前的历史扫描会成为恒红门禁，SECRETS 走仓库专属适配层
#      （只拦新增明文特征 + 新增 commit 的 gitleaks），不翻全历史。
#   4. 进度源是 TODO.md（历史流水账 + 唯一进度源）；长期计划放 tasks/ 用状态头而非复选框。

# ── 扫描范围 ─────────────────────────────────────────────────────
# 2026-12-31 context-gate：本地基准测试草稿曾列为必需扫描路径，浅克隆的 doctor 因缺文件退出。
HARNESS_DOC_ROOTS="AGENTS.md README.md CONTRIBUTING.md TODO.md context docs/harness/skills.md tasks"
HARNESS_LAYERS="team harness-framework decisions project"
HARNESS_NESTED_LAYER="project"

# ── 预算 ─────────────────────────────────────────────────────────
HARNESS_BUDGETS="AGENTS.md:14000"

# ── 进度源 ───────────────────────────────────────────────────────
HARNESS_PROGRESS_FILE="TODO.md"
HARNESS_PROGRESS_SCOPE="doc-roots"
HARNESS_PROGRESS_ALLOW="archive/* .workbuddy/* reports/* components/* bootstrap/*"
HARNESS_PROGRESS_BASELINE="baselines/progress.baseline.txt"

# ── Skill 约定 ───────────────────────────────────────────────────
HARNESS_SKILL_DOC="docs/harness/skills.md"
HARNESS_SKILL_SECTION="Skills"
HARNESS_SKILL_ENTRY_DOCS="AGENTS.md"

# ── 文档责任 ─────────────────────────────────────────────────────
HARNESS_DOC_SYNC=1

# ── 敏感数据 ─────────────────────────────────────────────────────
# 本仓适配层 secrets-current 负责拦新增；kit 的 secrets 关闭避免历史恒红。
HARNESS_GITLEAKS="off"
HARNESS_IP_ALLOWLIST=""
HARNESS_SECRETS_ALLOW=""

# ── 经验文档格式 / 证据 ──────────────────────────────────────────
HARNESS_FORMAT_GLOBS="context/project/kubernetes/*/experience/*.md"
HARNESS_FORMAT_SECTIONS="症状;关键陷阱|陷阱;处理"
HARNESS_FORMAT_BASELINE="baselines/format.baseline.txt"
HARNESS_EVIDENCE_GLOBS="context/project/kubernetes/*/experience/*.md"
HARNESS_EVIDENCE_SECTION="证据"
HARNESS_EVIDENCE_LABELS="log trace metric alert kubectl code blame db repro ssh command"

# ── frontmatter affects ──────────────────────────────────────────
HARNESS_AFFECTS_ROOTS="context"

# ── 退役物横幅 ───────────────────────────────────────────────────
HARNESS_RETIRED_ROOTS=""
HARNESS_RETIRED_TERMS=""
HARNESS_RETIRED_BANNERS="存量|退役|历史|迁移期|已删除|已停用|不再|已改|撤销|uninstall|孤儿|已迁|不存在|延期"

# ── INDEX 单元格长度 ─────────────────────────────────────────────
HARNESS_INDEX_LINE_LIMITS="context/INDEX.md:120 context/**/INDEX.md:200"

# ── 实现单完成自检 ───────────────────────────────────────────────
# 长期计划放 tasks/*.md，用 Status: done 而非复选框（避免第二进度源）。
HARNESS_SELFCHECK_GLOBS="tasks/*.md"
HARNESS_SELFCHECK_STATUS="^> \*\*Status\*\*: *\`done\`"
HARNESS_SELFCHECK_SECTION="完成自检"
HARNESS_SELFCHECK_SEPARATOR="——"

# ── 基线 ─────────────────────────────────────────────────────────
HARNESS_PATHREF_BASELINE="baselines/pathref.baseline.txt"

# ── canary ───────────────────────────────────────────────────────
HARNESS_CANARY_EXTERNAL="components infra tools bootstrap hosts archive tests"

# ── 检查开关 ─────────────────────────────────────────────────────
# public-ip：本仓公网 IP 是拓扑事实；secrets：历史欠债恒红，改由 secrets-current 拦新增。
HARNESS_DISABLED_CHECKS="public-ip secrets"
HARNESS_CHECKS=""
HARNESS_EXTRA_CHECKS_DIR="harness/adapters"

# ── 文档责任映射 ─────────────────────────────────────────────────
HARNESS_BASE_REF=""

# ── 线上配置漂移（LIVE-DRIFT 适配层）─────────────────────────────
# 用户约定（2026-12-31）：本地对应的配置文件是线上配置的唯一真相源；改线上必须先改本地
# 再 apply。适配层把「仓库管理的 Helm release 线上 user-supplied values」与本地
# values.yaml 渲染结果逐字段比对，不等即红（触发事故：vector helm --set、CNP 只改线上）。
# auto：有 helm 且集群可达才校验，不可达跳过（CI 无 kubeconfig）；required：不可达即红；
# off：跳过（canary 沙箱隔离）。写成 ${VAR:-auto} 以便 canary/离线用环境变量覆盖。
HARNESS_LIVE_DRIFT="${HARNESS_LIVE_DRIFT:-auto}"
HARNESS_LIVE_DRIFT_CONFIG_ENV="bootstrap/config.hosting.env"
# install.sh 会额外 -f 动态生成值文件（依赖集群里装了哪些后端），无法与 values.yaml 逐字比
HARNESS_LIVE_DRIFT_SKIP="opentelemetry opentelemetry-node"
# 存量漂移基线（反向棘轮：漂移消除后必须删行）
HARNESS_LIVE_DRIFT_BASELINE="baselines/live-drift.baseline.txt"
