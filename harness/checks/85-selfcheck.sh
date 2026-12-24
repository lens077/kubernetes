#!/usr/bin/env bash
# id: selfcheck
# tag: SELFCHECK
# desc: 实现单标 done 时必须有「完成自检」且每条带证据
# config: HARNESS_SELFCHECK_GLOBS HARNESS_SELFCHECK_STATUS HARNESS_SELFCHECK_SECTION
#         HARNESS_SELFCHECK_SEPARATOR
#
# 「写完代码 = 任务完成」是 AI 交付最常见的假成功；自检行没有证据等于没自检。
# 默认关闭（GLOBS 为空）：这是 issue 工作流的约定，不是每个仓库都有。

. "$HARNESS_KIT/lib/util.sh"
H_FAILS=0

if [ -z "$HARNESS_SELFCHECK_GLOBS" ]; then
  h_pass "未配置实现单自检，跳过"
  exit 0
fi

sec="$HARNESS_SELFCHECK_SECTION"

while IFS= read -r file; do
  grep -qE "$HARNESS_SELFCHECK_STATUS" "$file" || continue
  if ! grep -qE "^## $sec" "$file"; then
    h_fail SELFCHECK "$file 标了 done 却没有「## $sec」小节"
    continue
  fi
  # 本仓适配（2026-12-24）：修成「复选框 **或** 普通列表项」。
  # 事故：`context/decisions/proposed/2026-12-08-tasks-status-over-checkbox.md` 与
  # `harness.config.sh` 的 HARNESS_SELFCHECK 注释都写明 tasks/ 用 Status 状态头 + **普通列表**
  # 不放复选框（PROGRESS-SRC 会拦 tasks/ 里任何 `- [ ]`）；kit 版这条却只认 `- [x]` / `- [ ]`。
  # 两条判定互斥 → 写 done 计划只能二选一违规，上一份 `host-metrics-unification.md`
  # 是靠把它 7 个复选框塞进 baselines/progress.baseline.txt 绕开的（基线本应只记存量）。
  # 按决策意图改这里：普通 `- ` 条目同样算自检项，仍强制每条带 —— 证据
  # （探针 harness/canary/probes/SELFCHECK.sh 注错的是「缺 —— 证据」，两种写法下都仍会红；
  #   正样本 positives/SELFCHECK.sh 两种写法都放行）。
  items=$(awk -v s="## $sec" '$0 == s {on=1; next} on && /^## / {on=0} on && /^- (\[[ xX]\] )?/ {print}' "$file")
  if [ -z "$items" ]; then
    h_fail SELFCHECK "$file 的「$sec」下没有任何 \`- [x]\` / \`- [ ]\` / \`- \` 条目"
    continue
  fi
  while IFS= read -r it; do
    [ -z "$it" ] && continue
    tail_part="${it#*$HARNESS_SELFCHECK_SEPARATOR}"
    if [ "$tail_part" = "$it" ] || [ -z "$(printf '%s' "$tail_part" | tr -d '[:space:]')" ]; then
      h_fail SELFCHECK "$file 自检条目缺 \`$HARNESS_SELFCHECK_SEPARATOR\` 后的证据/原因：${it}"
    fi
  done <<< "$items"
done < <(h_glob_files "$HARNESS_SELFCHECK_GLOBS")

[ "$H_FAILS" -eq 0 ] && h_pass "实现单自检合规"
[ "$H_FAILS" -eq 0 ]
