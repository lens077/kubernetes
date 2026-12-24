#!/usr/bin/env bash
# 正样本：done 的实现单，自检条目都带证据 → 必须放行。
# 2026-12-24 本仓适配：
#   1) 状态头改成本仓配置的格式（`> **Status**: \`done\``）——原样本写 `Status: done`
#      命不中 HARNESS_SELFCHECK_STATUS，整篇被跳过，这个正样本其实恒绿、没测到判定；
#   2) 补一条普通 `- ` 条目：本仓 tasks/ 按决策不放复选框（见 checks/85-selfcheck.sh 注释），
#      两种写法都必须放行，否则「不放复选框」的决策会把合规计划判红。
sb="$1"
cat >> "$sb/harness.config.sh" <<'EOF'
HARNESS_SELFCHECK_GLOBS=".scratch/*/issues/*.md"
EOF
mkdir -p "$sb/.scratch/canary/issues"
cat > "$sb/.scratch/canary/issues/tmp-canary-selfcheck-ok.md" <<'EOF'
# 实现单

> **Status**: `done`
> **Updated**: 2026-12-24

## 完成自检

- [x] 跑了门禁 —— harness 16/16 通过
- [ ] 未跑远端 CI —— 分支未 push
- 主机侧 timer 已核对 —— `systemctl list-timers` 6 台一致
EOF
