#!/usr/bin/env bash
# id: secrets-current
# tag: SECRETS
# desc: 新增配置里不得出现明文凭据（相对基准提交，只拦新增，不翻历史）
# config: 无
# fast: 1
#
# 本仓专属：历史泄露 86 处已在 TODO.md「安全：历史凭据清理」登记为待处置项，
# 让 gitleaks 全历史 fail-closed 会得到一个恒红门禁（与恒绿同样失效）。
# 本检查只扫「本次改动引入的行」，新增明文必红，存量不算。
# 历史清理由 TODO 项单独推进，处置完成后再切 kit 的 secrets 全历史检查。

. "$HARNESS_KIT/lib/util.sh"
H_FAILS=0

base="${HARNESS_BASE_REF:-HEAD}"
git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1 || { h_pass "非 git 仓库，跳过"; exit 0; }

# 取本次改动的新增行（工作区 + 暂存区），只看新增内容。
added=$(cd "$REPO_ROOT" && {
  git diff --unified=0 "$base" -- '*.md' '*.sh' '*.yaml' '*.yml' '*.env' '*.toml' 2>/dev/null
  git diff --cached --unified=0 -- '*.md' '*.sh' '*.yaml' '*.yml' '*.env' '*.toml' 2>/dev/null
} | grep '^+' | grep -v '^+++' || true)

if [ -n "$added" ]; then
  hits=$(printf '%s\n' "$added" | grep -nE -e '-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----' \
    -e 'AKIA[0-9A-Z]{16}' \
    -e '(password|passwd|secret|api[_-]?key|token)[[:space:]]*[:=][[:space:]]*"[^"$]{8,}"' || true)
  while IFS= read -r hit; do
    [ -z "$hit" ] && continue
    h_fail SECRETS "新增行含疑似明文凭据：$hit"
  done <<< "$hits"
fi

[ "$H_FAILS" -eq 0 ] && h_pass "本次改动未引入明文凭据"
[ "$H_FAILS" -eq 0 ]
