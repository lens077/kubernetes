#!/usr/bin/env bash
# verify-context.sh — 知识层门禁入口（实现来自 harness-kit + 本仓适配层）。
#
# 入口契约：无参数 / fast 参数，退出码 0 通过 / 1 违规 / 2 配置或环境错误。
#
#   bash scripts/verify-context.sh          # 全量
#   bash scripts/verify-context.sh fast     # 快检（pre-commit 用）
#
# kit 的 bin/harness 提供 check/canary/doctor；本入口保持仓库原有的稳定路径。

set -euo pipefail

root=$(git rev-parse --show-toplevel) || { echo "verify-context: 不在 git 仓库内" >&2; exit 2; }
cd "$root"

export HARNESS_REPO_ROOT="$root"
export HARNESS_CONFIG="$root/harness.config.sh"

# shellcheck source=../harness/lib/config.sh
. "$root/harness/lib/config.sh"
# shellcheck source=../harness/lib/util.sh
. "$root/harness/lib/util.sh"
# shellcheck source=../harness/lib/runner.sh
. "$root/harness/lib/runner.sh"

h_detect_roots
h_load_config
h_config_validate

h_run_checks "${1:-all}"
