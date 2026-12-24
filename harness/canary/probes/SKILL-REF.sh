#!/usr/bin/env bash
# 注错：登记一条「缺失」skill，入口文档要求执行它。
# 环境变量优先（canary selfcheck 用），未传则从沙箱 harness.config.sh 读（真实 canary 用）。
sb="$1"
cfg="$sb/harness.config.sh"
skill_doc=${HARNESS_SKILL_DOC:-}
[ -z "$skill_doc" ] && skill_doc=$(grep '^HARNESS_SKILL_DOC=' "$cfg" 2>/dev/null | head -1 | cut -d'"' -f2)
[ -z "$skill_doc" ] && skill_doc="docs/skills.md"
entry_docs=${HARNESS_SKILL_ENTRY_DOCS:-}
[ -z "$entry_docs" ] && entry_docs=$(grep '^HARNESS_SKILL_ENTRY_DOCS=' "$cfg" 2>/dev/null | head -1 | cut -d'"' -f2)
[ -z "$entry_docs" ] && entry_docs="AGENTS.md"

reg="$sb/$skill_doc"
if [ ! -f "$reg" ]; then echo "SKILL-REF 探针：登记表不存在 $reg" >&2; exit 1; fi
printf '| `canary-ghost` | 缺失 | canary 注错样本 |\n' >> "$reg"
for e in $entry_docs; do
  if [ -f "$sb/$e" ]; then printf '\n本仓要求执行 `/canary-ghost`。\n' >> "$sb/$e"; fi
done
