#!/usr/bin/env bash
# 注错：tasks/*.md 标 Status: `done`，完成自检条目缺 —— 证据分隔符。
# 2026-12-24 本仓适配：自检条目两种写法都算（`- [x] ` 与普通 `- `），探针改用普通列表形式注错，
# 证明放宽写法后「缺 —— 证据」仍会被拦（否则等于把这条检查改成了恒绿）。
sb="$1"
cat > "$sb/tasks/tmp-canary-selfcheck.md" <<'EOT'
> **Status**: `done`
> **Updated**: 2026-12-08

# canary 注错样本

## 完成自检

- 跑了门禁
EOT
