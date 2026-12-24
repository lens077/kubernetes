#!/usr/bin/env bash
# 注错：在进度源之外写任务复选框。本仓 DOC_ROOTS 用 docs/harness/skills.md。
sb="$1"
printf '\n- [ ] canary 待办\n' >> "$sb/docs/harness/skills.md"
