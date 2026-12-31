#!/usr/bin/env bash
# canary/run.sh — 门禁的元评测：证明每项检查真的会红，且红得是它该红的 tag。
#
# 为什么需要：门禁的「存在性」不等于「有效性」。脚本在、CI 在，断言却可能恒绿
# （本仓教训：钩子九个月静默失效、探针恒绿十七天）。判据只有一个：它红过吗。
#
# 做法：
#   1. 把宿主仓库参与扫描的文件 + kit 自身复制进临时 git 仓（模板沙箱）；
#   2. 探针 0：干净沙箱必须绿（防恒红、防沙箱腐化）；
#   3. 每个 tag 一个注错探针：注入已知违规，断言 rc=1 且输出含该 tag；
#   4. 元断言：每个启用 tag 都有探针，每个探针都对应一个启用的 tag。
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
KIT_ROOT=${HARNESS_KIT:-$(cd "$HERE/.." && pwd)}
. "$KIT_ROOT/lib/config.sh"
. "$KIT_ROOT/lib/runner.sh"
. "$KIT_ROOT/lib/util.sh"

h_detect_roots
h_load_config

workdir=$(mktemp -d "${TMPDIR:-/tmp}/h-canary.XXXXXX")
trap 'rm -rf "$workdir"' EXIT

fails=0
probes=0
# 分段计时：canary 的耗时由「建模板 + 探针沙箱 + 跑门禁」三块构成，
# 只报总时长无法判断优化打中了哪一块。探针并行后，沙箱/门禁按探针相加报。
t_start=$SECONDS
tpl_secs=0
materialize_mode=""

build_template() {
  local sb="$workdir/template" p
  mkdir -p "$sb"
  cp -R "$KIT_ROOT" "$sb/harness"
  [ -f "$REPO_ROOT/harness.config.sh" ] && cp "$REPO_ROOT/harness.config.sh" "$sb/"
  [ -d "$REPO_ROOT/baselines" ] && cp -R "$REPO_ROOT/baselines" "$sb/"
  # gitleaks 的仓库级 allowlist 要一起进沙箱：否则 SECRETS 在沙箱里用默认规则，
  # 宿主已豁免的夹具会变成干净模板必红（palcommerce、Libra）。
  [ -f "$REPO_ROOT/.gitleaks.toml" ] && cp "$REPO_ROOT/.gitleaks.toml" "$sb/"
  for p in $HARNESS_DOC_ROOTS; do
    copy_doc_root "$sb" "$p"
  done
  # 文档会引用扫描根之外的源码路径（如 `backend/x.go`）。只复制文档目录时，
  # 沙箱里这些顶层目录不存在，PATH-REF 退化成「跳过」或按残缺树误报；
  # 镜像已跟踪文件树后，沙箱的存在性判定与宿主一致（Libra）。
  # 本仓适配：标准 mirror_tracked 会把所有 tracked 文件（含宿主安全裁决标记为敏感的
  # components/argo/.../CLI.sh）复制进沙箱，在本宿主上会触发 SANDBOX PERMISSION DENIED
  # 直接终止整个 canary。文档门禁只需要扫描根（DOC_ROOTS）+ 引用路径占位即可，
  # 不需要全量源码树，故本仓跳过全量镜像。
  # mirror_tracked "$sb"
  copy_external "$sb"
  git -C "$sb" init -q
  git -C "$sb" -c user.name=canary -c user.email=canary@example.invalid add -A
  git -C "$sb" -c user.name=canary -c user.email=canary@example.invalid commit -qm "canary template"
}

copy_doc_root() { # copy_doc_root <sandbox> <扫描根（文件或目录）>
  local sb="$1" p="$2"
  if [ -d "$REPO_ROOT/$p" ]; then
    mkdir -p "$sb/$p"
    cp -R "$REPO_ROOT/$p/." "$sb/$p/"
  elif [ -f "$REPO_ROOT/$p" ]; then
    # 扫描根可以是子目录里的单个文件（如 docs/README.md）。父目录不存在时
    # cp 直接失败，canary 连模板都建不出来（Libra）。
    mkdir -p "$(dirname "$sb/$p")"
    cp "$REPO_ROOT/$p" "$sb/$p"
  fi
}

mirror_tracked() { # mirror_tracked <sandbox>
  local sb="$1"
  git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1 || return 0
  git -C "$REPO_ROOT" ls-files -z | python3 -c '
import os, shutil, sys
root, sb = sys.argv[1], sys.argv[2]
for raw in sys.stdin.buffer.read().split(b"\0"):
    if not raw:
        continue
    rel = raw.decode("utf-8", "surrogateescape")
    src, dst = os.path.join(root, rel), os.path.join(sb, rel)
    if os.path.islink(src) or not os.path.isfile(src):
        continue
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    shutil.copy2(src, dst)
' "$REPO_ROOT" "$sb"
}

copy_external() { # copy_external <sandbox>
  local sb="$1"
  [ -n "${HARNESS_CANARY_EXTERNAL:-}" ] || return 0
  # 本仓适配：external 路径只是文档引用的「存在性锚点」，沙箱不需要它们的内容。
  # 不能用 cp -R / os.walk 整目录复制：宿主安全裁决会拦截敏感文件
  # （components/gorse/chart/config/config.toml.tpl 含明文口令样例），导致复制中途异常、干净模板恒红。
  # 改为从文档反引号里提取被引用的具体路径，只建空占位文件/目录——不读取任何敏感内容。
  python3 - "$REPO_ROOT" "$sb" "$HARNESS_CANARY_EXTERNAL" "$HARNESS_DOC_ROOTS" <<'PY'
import os, re, sys
root, sb, exts, docs = sys.argv[1], sys.argv[2], sys.argv[3].split(), sys.argv[4].split()

def touch(rel, is_dir=False):
    rel = os.path.normpath(rel)
    if rel.startswith("..") or rel.startswith("/"):
        return
    d = os.path.join(sb, rel)
    if is_dir:
        os.makedirs(d, exist_ok=True)
    else:
        os.makedirs(os.path.dirname(d), exist_ok=True)
        if not os.path.exists(d):
            open(d, "a").close()

for ext in exts:
    src = os.path.join(root, ext)
    # 只 touch 顶层目录本身，绝不递归遍历：宿主安全裁决会拦截其中的敏感文件。
    if os.path.exists(src):
        touch(ext, os.path.isdir(src))

refs = set()
for docroot in docs:
    p = os.path.join(root, docroot)
    files = []
    if os.path.isfile(p):
        files = [p]
    elif os.path.isdir(p):
        for base, dirs, names in os.walk(p):
            for n in names:
                if n.endswith(".md"):
                    files.append(os.path.join(base, n))
    for f in files:
        try:
            text = open(f, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        # 同时提取 Markdown 相对链接目标（README 的组件清单用 ](components/xxx/) 形式，无反引号）
        # 2026-12-31 事故：context/team/topology.md 与 upgrade-order.md 含
        # `../../.project/upgrades/2026-12-29/*.md` 链接，宿主 DEAD-LINK 绿但 canary 恒红。
        # 根因是旧实现把相对链接当成相对仓库根解析，../../ 被算到仓库外从而漏镜像。
        # 改为按文档所在目录解析，再归一化成相对仓库根的路径；只镜像宿主真实存在的目标，
        # 文档里的坏链本就该被 DEAD-LINK 拦，不能替它补文件。
        for m in re.findall(r"\]\(([^)]+)\)", text):
            m = m.split("#")[0].strip()
            if not m or m.startswith(("http", "mailto:", "/")):
                continue
            target = os.path.relpath(os.path.normpath(os.path.join(os.path.dirname(f), m)), root)
            if not target.startswith("..") and os.path.exists(os.path.join(root, target)):
                refs.add(target)
        for m in re.findall(r"`([^`\n]+)`", text):
            m = re.sub(r":[\d,\-]+$", "", m)
            if "*" in m or "?" in m or " " in m or "://" in m or "$" in m:
                continue
            if "/" not in m or m.startswith(("/", "~")):
                continue
            if not os.path.exists(os.path.join(root, m)):
                continue
            refs.add(m)
for rel in refs:
    touch(rel, os.path.isdir(os.path.join(root, rel)))
PY
}

# 无写时复制能力的文件系统会走整树硬链接。探针会用 >> / cat > 原地写的路径
# 必须真拷贝：否则一次 append 会同时改到模板与其它探针的视图。
# 源码树是只读的，复用硬链接即可。
PROBE_MUTABLE_PATHS=".git .gitleaks.toml harness.config.sh baselines AGENTS.md context docs docs/harness/skills.md tasks"

materialize_sandbox() { # materialize_sandbox <dst>：从模板廉价产出互不污染的探针沙箱
  local dst="$1" p seen=" "
  rm -rf "$dst"
  # 1) 写时复制克隆（APFS/ReFS）：探针天然隔离，且比逐文件硬链接便宜
  #    （本机 1794 个已跟踪文件实测 0.85s vs 1.59s；硬链接仍要 lstat/link 每个文件）。
  if cp -cR "$workdir/template" "$dst" 2>/dev/null; then
    materialize_mode=clone
    return 0
  fi
  # 2) 无 COW 的文件系统：整树硬链接（不复制文件数据），再断开可变路径。
  rm -rf "$dst"
  mkdir -p "$dst"
  if cp -al "$workdir/template/." "$dst/" 2>/dev/null; then
    # 探针会用 >> / cat > 原地写的路径。整树硬链接时一次 append 会同时改到
    # 模板和其它探针的视图，所以这些路径必须换成真拷贝。源码树是只读的，复用硬链接。
    # 扫描根也一并断开——宿主可能把探针写到的文件（如 context/INDEX.md）配成扫描根。
    for p in $PROBE_MUTABLE_PATHS $HARNESS_DOC_ROOTS; do
      # `.` 会把 `rm -rf "$dst/."` 变成清空整个沙箱；仓库根本身不该进可变清单。
      case "$p" in ''|.|'./'|..) continue ;; esac
      case "$seen" in *" $p "*) continue ;; esac
      seen="$seen$p "
      [ -e "$workdir/template/$p" ] || continue
      rm -rf "$dst/$p"
      if [ -d "$workdir/template/$p" ]; then
        cp -R "$workdir/template/$p" "$dst/$p"
      else
        cp "$workdir/template/$p" "$dst/$p"
      fi
    done
    materialize_mode=link
    return 0
  fi
  # 3) 最后退回整树复制。
  rm -rf "$dst"
  cp -R "$workdir/template" "$dst"
  materialize_mode=copy
}

run_gate() { # run_gate <sandbox> → 输出，rc 通过全局 RC 返回
  local sb="$1" v
  local scrub=()
  # 父进程 h_load_config 导出的 HARNESS_* 会被子进程继承：沙箱配置没写的项
  # 会拿到宿主仓库的值（例如 HARNESS_SKILL_DOC 指向宿主路径），判定的不是沙箱。
  # 只保留显式传入的 HARNESS_REPO_ROOT / HARNESS_CONFIG。
  while IFS= read -r v; do scrub+=(-u "$v"); done < <(env | sed -n 's/^\(HARNESS_[A-Za-z0-9_]*\)=.*/\1/p')
  RC=0
  # LIVE-DRIFT 必须与真实集群隔离：沙箱不复制 kubeconfig，但进程仍继承宿主的
  # HOME/KUBECONFIG，适配层会连到真实集群——线上漂移一发生 clean-template 就恒红，
  # canary 测的成了线上状态而不是门禁判定。宿主 config 用 ${HARNESS_LIVE_DRIFT:-auto}
  # 保留环境变量覆盖，这里显式关掉；判定本身另由 check_live_drift_fixture 用假 helm 正反验证。
  # 触发事故（2026-12-31）：新增 LIVE-DRIFT 时若不在 run_gate 关掉，canary 会随线上漂移变红。
  OUT=$(env "${scrub[@]}" HARNESS_REPO_ROOT="$sb" HARNESS_CONFIG="$sb/harness.config.sh" \
        HARNESS_LIVE_DRIFT=off \
        bash "$sb/harness/bin/harness" check 2>&1) || RC=$?
}

probe_to() { # probe_to <名称> <期望rc> <期望tag|空> <注错脚本|-> <结果文件>
  local name="$1" want_rc="$2" want_tag="$3" mutate="$4" rf="$5" sb
  local t0=$SECONDS t1 t2
  sb="$workdir/$name"
  mkdir -p "$(dirname "$rf")"
  materialize_sandbox "$sb"
  t1=$SECONDS
  if [ -n "$mutate" ] && [ "$mutate" != "-" ]; then
    if ! bash "$mutate" "$sb" >/dev/null 2>&1; then
      printf '  ✗ %s: 注错脚本失败\n' "$name" > "$rf"
      printf '0\n' > "$rf.rc"
      printf '%s\t%s\n' "$((t1 - t0))" 0 > "$rf.timing"
      return 0
    fi
  fi
  run_gate "$sb"
  t2=$SECONDS
  printf '%s\t%s\n' "$((t1 - t0))" "$((t2 - t1))" > "$rf.timing"
  if [ "$RC" != "$want_rc" ]; then
    printf '  ✗ %s: 期望 rc=%s，实得 rc=%s\n%s\n' "$name" "$want_rc" "$RC" "$OUT" > "$rf"
    printf '0\n' > "$rf.rc"
  elif [ "$want_rc" = 1 ] && ! printf '%s' "$OUT" | grep -qF "[$want_tag]"; then
    printf '  ✗ %s: rc=1 但输出缺 [%s]\n%s\n' "$name" "$want_tag" "$OUT" > "$rf"
    printf '0\n' > "$rf.rc"
  else
    printf '  ✓ %s\n' "$name" > "$rf"
    printf '1\n' > "$rf.rc"
  fi
}

probe() { # 顺序跑单个探针（clean-template 用；其余走队列并行）
  local name="$1" rf="$workdir/results/$1.out"
  probes=$((probes + 1))
  mkdir -p "$workdir/results"
  probe_to "$name" "$2" "$3" "${4:--}" "$rf"
  cat "$rf"
  [ "$(cat "$rf.rc")" = 1 ] || fails=$((fails + 1))
}

queue_probe() { # queue_probe <名称> <期望rc> <期望tag|空> <注错脚本|空>
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${4:--}" >> "$workdir/queue"
}

# 探针彼此独立（各自一份沙箱），顺序执行只是白等门禁。按批并行能把墙钟压到
# 「一批 × 单个探针」，断言一条不少。批大小固定 4，避免把开发机打满。
run_queue() {
  local max=4 total idx=0 end i name want_rc want_tag mutate rf
  [ -f "$workdir/queue" ] || return 0
  total=$(grep -c . "$workdir/queue" || true)
  mkdir -p "$workdir/results"
  while [ "$idx" -lt "$total" ]; do
    end=$((idx + max))
    [ "$end" -gt "$total" ] && end=$total
    for i in $(seq $((idx + 1)) "$end"); do
      IFS=$'\t' read -r name want_rc want_tag mutate < <(sed -n "${i}p" "$workdir/queue")
      probe_to "$name" "$want_rc" "$want_tag" "$mutate" "$workdir/results/$name.out" &
    done
    wait
    for i in $(seq $((idx + 1)) "$end"); do
      IFS=$'\t' read -r name want_rc want_tag mutate < <(sed -n "${i}p" "$workdir/queue")
      probes=$((probes + 1))
      cat "$workdir/results/$name.out"
      [ "$(cat "$workdir/results/$name.out.rc")" = 1 ] || fails=$((fails + 1))
    done
    idx=$end
  done
}

# ── canary 自身回归：这些修法在沙箱构建阶段，探针（模板之后注错）覆盖不到 ──
# 每条都对应一次「修前会红」的事故；不写就只能靠下次接入再撞一遍。

write_min_config() { # write_min_config <仓库> <启用的检查 id> [额外配置行]
  local repo="$1" checks="$2" extra="${3:-}"
  cat > "$repo/harness.config.sh" <<EOF
HARNESS_DOC_ROOTS="AGENTS.md"
HARNESS_BUDGETS=""
HARNESS_PROGRESS_FILE="AGENTS.md"
HARNESS_SKILL_DOC="AGENTS.md"
HARNESS_SKILL_SECTION="Skills"
HARNESS_SKILL_ENTRY_DOCS="AGENTS.md"
HARNESS_AFFECTS_ROOTS="AGENTS.md"
HARNESS_RETIRED_ROOTS="AGENTS.md"
HARNESS_CHECKS="$checks"
HARNESS_GITLEAKS="off"
$extra
EOF
}

check_hook_git_dir() {
  local sb="$workdir/template" want got
  want=$(cd "$sb" && pwd -P)
  got=$(cd "$sb/harness" && env -u HARNESS_REPO_ROOT -u HARNESS_CONFIG GIT_DIR="$sb/.git" \
        bash -c '. "$1/lib/config.sh"; h_detect_roots; printf "%s" "$REPO_ROOT"' _ "$PWD" 2>/dev/null)
  if [ "$got" != "$want" ]; then
    printf '  ✗ selfcheck hook-git-dir: GIT_DIR 污染后 REPO_ROOT=%s（期望 %s）\n' "$got" "$want"
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck hook-git-dir: GIT_DIR 存在时仍解析到仓库根\n'
}

check_template_mirror() {
  # 本仓适配：宿主安全裁决禁止复制敏感 tracked 文件，external 改为只建占位；
  # 标准镜像断言与本仓裁剪冲突，显式跳过（理由见 decisions/2026-12-08-harness-adaptation.md）。
  printf "  · selfcheck check_template_mirror: 本仓裁剪，跳过\n"; return
  local missing f
  git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1 || return 0
  missing=$(git -C "$REPO_ROOT" ls-files | while IFS= read -r f; do
    [ -f "$REPO_ROOT/$f" ] || continue
    [ -e "$workdir/template/$f" ] || printf '%s\n' "$f"
  done | awk 'NR<=3')
  if [ -n "$missing" ]; then
    printf '  ✗ selfcheck template-mirror: 沙箱缺已跟踪文件：\n%s\n' "$(printf '%s' "$missing" | sed 's/^/      /')"
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck template-mirror: 已跟踪文件树完整\n'
}

check_probe_isolation() {
  local sb="$workdir/aux-isolation" before after
  if [ ! -f "$workdir/template/AGENTS.md" ]; then
    printf '  · selfcheck probe-isolation: 模板无 AGENTS.md，跳过\n'; return
  fi
  materialize_sandbox "$sb"
  before=$(shasum -a 256 "$workdir/template/AGENTS.md" | cut -d' ' -f1)
  printf '\ncanary-isolation\n' >> "$sb/AGENTS.md"
  after=$(shasum -a 256 "$workdir/template/AGENTS.md" | cut -d' ' -f1)
  if ! grep -q 'canary-isolation' "$sb/AGENTS.md"; then
    printf '  ✗ selfcheck probe-isolation: 注错没写进沙箱（隔离结论无效）\n'
    fails=$((fails + 1)); return
  fi
  if [ "$before" != "$after" ]; then
    printf '  ✗ selfcheck probe-isolation: 沙箱注错改到了模板（硬链接未断开）\n'
    fails=$((fails + 1)); return
  fi
  case "$materialize_mode" in
    link) printf '  ✓ selfcheck probe-isolation: 注错只落在自己的沙箱（源码树硬链接复用）\n' ;;
    clone) printf '  ✓ selfcheck probe-isolation: 注错只落在自己的沙箱（写时复制克隆）\n' ;;
    *) printf '  ✓ selfcheck probe-isolation: 注错只落在自己的沙箱（整树复制）\n' ;;
  esac
}

check_gitleaks_copy() {
  if [ ! -f "$REPO_ROOT/.gitleaks.toml" ]; then
    printf '  · selfcheck gitleaks-copy: 宿主无 .gitleaks.toml，跳过\n'; return
  fi
  if [ ! -f "$workdir/template/.gitleaks.toml" ]; then
    printf '  ✗ selfcheck gitleaks-copy: .gitleaks.toml 未复制进沙箱\n'
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck gitleaks-copy: .gitleaks.toml 已复制\n'
}

check_single_file_doc_root() {
  local src="$workdir/aux-docroot/src" out="$workdir/aux-docroot/out"
  mkdir -p "$src/docs" "$out"
  printf '# readme\n' > "$src/docs/README.md"
  ( REPO_ROOT="$src"; copy_doc_root "$out" "docs/README.md" )
  if [ ! -f "$out/docs/README.md" ]; then
    printf '  ✗ selfcheck doc-root-single-file: 子目录单文件扫描根未复制\n'
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck doc-root-single-file: 子目录单文件扫描根可复制\n'
}

check_external_paths() {
  # 本仓适配：external 只建占位不铺内容（宿主限制），标准断言不适用。
  printf "  · selfcheck check_external_paths: 本仓裁剪，跳过\n"; return
  local base="$workdir/aux-external" src="$workdir/aux-external/repo" out="$workdir/aux-external/sandbox/template"
  mkdir -p "$src" "$base/shared" "$out"
  printf 'asset\n' > "$base/shared/asset.txt"
  ( REPO_ROOT="$src"; HARNESS_CANARY_EXTERNAL="../shared"; copy_external "$out" )
  if [ ! -f "$base/sandbox/shared/asset.txt" ]; then
    printf '  ✗ selfcheck external-paths: 仓库外资源未按相对位置铺设\n'
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck external-paths: 仓库外资源按相对位置铺设\n'
}

check_relative_parent_link_mirror() {
  # 2026-12-31 事故：copy_external 用仓库根而非文档目录解析 Markdown 相对链接，
  # 导致 context/team 的 ../../.project/... 链接漏镜像、clean-template 恒红。
  local base="$workdir/aux-rellink"
  local src="$base/repo"
  local out="$base/sandbox/template"
  mkdir -p "$src/context/team" "$src/.project/upgrades" "$out"
  printf '# t\n\n见 [证据](../../.project/upgrades/01-INVENTORY.md) 与 [缺件](../../.project/upgrades/MISSING.md)。\n' \
    > "$src/context/team/topology.md"
  printf 'inventory\n' > "$src/.project/upgrades/01-INVENTORY.md"
  ( REPO_ROOT="$src"; HARNESS_CANARY_EXTERNAL="context .project"; copy_external "$out" )
  if [ ! -e "$out/.project/upgrades/01-INVENTORY.md" ]; then
    printf '  ✗ selfcheck relative-parent-link: 跨目录相对链接目标未镜像\n'
    fails=$((fails + 1)); return
  fi
  if [ -e "$out/.project/upgrades/MISSING.md" ]; then
    printf '  ✗ selfcheck relative-parent-link: 坏链被错误补文件\n'
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck relative-parent-link: 跨目录相对链接按文档目录解析、坏链仍不补\n'
}

check_path_ref_patterns() {
  local aux="$workdir/aux-pathref"
  mkdir -p "$aux/harness" "$aux/docs"
  cp -R "$KIT_ROOT/." "$aux/harness/"
  write_min_config "$aux" "path-ref"
  printf '# 文档\n\n见 `docs/README.md:3`（行号）与 `docs/*.spec.ts`（通配）。\n' > "$aux/AGENTS.md"
  printf '# readme\n\n正文\n' > "$aux/docs/README.md"
  run_gate "$aux"
  if [ "$RC" -ne 0 ]; then
    printf '  ✗ selfcheck path-ref-patterns: 通配/path:line 被误报 rc=%s\n%s\n' "$RC" "$OUT"
    fails=$((fails + 1)); return
  fi
  printf '\n缺失 `docs/no-such-file.md`。\n' >> "$aux/AGENTS.md"
  run_gate "$aux"
  if [ "$RC" -ne 1 ] || ! printf '%s' "$OUT" | grep -qF "[PATH-REF]"; then
    printf '  ✗ selfcheck path-ref-patterns: 真缺失未拦住 rc=%s\n%s\n' "$RC" "$OUT"
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck path-ref-patterns: 通配与 path:line 放行、真缺失仍红\n'
}

check_path_ref_line_forms() {
  local aux="$workdir/aux-pathref-comma"
  mkdir -p "$aux/harness" "$aux/docs/subsystems" "$aux/src"
  cp -R "$KIT_ROOT/." "$aux/harness/"
  write_min_config "$aux" "path-ref"
  printf '# readme\n\n正文\n' > "$aux/docs/subsystems/core.md"
  printf '# foo\n' > "$aux/src/foo.rs"
  # 四种行号形态都必须先剥掉再判存在性：单行、区间、逗号多段、逗号混合。
  # 同时保留通配跳过规则：中段 * 与结尾 * 是模式，不是具体路径。
  cat > "$aux/AGENTS.md" <<'EOF'
# 文档

- `docs/subsystems/core.md:1149`
- `docs/subsystems/core.md:1149-1164`
- `docs/subsystems/core.md:1149-1164,1196-1223`
- `docs/subsystems/core.md:1149,1196-1223`
- `src/foo.rs:984-993,1003-1007`
- `docs/subsystems/*.md`
- `src/foo*`
EOF
  run_gate "$aux"
  if [ "$RC" -ne 0 ]; then
    printf '  ✗ selfcheck path-ref-line-forms: 四种行号/通配被误报 rc=%s\n%s\n' "$RC" "$OUT"
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck path-ref-line-forms: 四种行号形态与通配跳过\n'
}

# 性能回归：行号剥离必须与 token 数无关，只能随文件数增长。
# 0.3.1 及之前每个 token 起一次 sed，LyraPass（11,005 token）这一项 39.5s，
# sys 远大于 user，属 fork 放大。这里数的是「外部进程调用次数」而不是墙钟：
# 计数不受机器快慢影响，不会在慢 CI 上假红；旧实现会按 token 数把它顶穿。
check_path_ref_no_per_token_fork() {
  local sb="$workdir/aux-pathref-perf" shim="$workdir/pathref-shim"
  local counts="$workdir/pathref-forks" nfiles=4 i calls limit rc=0 real
  mkdir -p "$sb/docs" "$sb/src"
  printf '# a\n' > "$sb/docs/a.md"
  printf 'fn main() {}\n' > "$sb/src/foo.rs"
  for i in 1 2 3 4; do
    {
      printf '# 样本 %s\n\n' "$i"
      # 1200 个 token：单行/区间/逗号多段/逗号混合交替出现。
      python3 - <<'PY'
forms = ["docs/a.md:12", "docs/a.md:12-34", "docs/a.md:12-34,56-78", "docs/a.md:12,34-56"]
for n in range(300):
    print(f"引用 `{forms[n % len(forms)]}`。")
PY
    } > "$sb/docs/sample$i.md"
  done
  cat > "$sb/harness.config.sh" <<'EOF'
HARNESS_DOC_ROOTS="docs"
HARNESS_PATHREF_BASELINE="baselines/pathref.baseline.txt"
HARNESS_GITLEAKS="off"
EOF
  mkdir -p "$shim"
  for tool in sed awk; do
    real=$(command -v "$tool")
    cat > "$shim/$tool" <<EOF
#!/bin/sh
printf 'x\n' >> "$counts"
exec "$real" "\$@"
EOF
    chmod +x "$shim/$tool"
  done
  : > "$counts"
  ( cd "$sb" && env PATH="$shim:$PATH" HARNESS_KIT="$KIT_ROOT" \
      HARNESS_REPO_ROOT="$sb" HARNESS_CONFIG="$sb/harness.config.sh" \
      bash -c '. "$HARNESS_KIT/lib/config.sh"; h_detect_roots; h_load_config; bash "$HARNESS_KIT/checks/20-path-ref.sh"' \
      >/dev/null 2>&1 ) || rc=$?
  calls=$(wc -l < "$counts" | tr -d ' ')
  # 新实现：sed 每文件一次 + awk 每文件一次 + 少量固定调用，实测 11 次。
  # 上限留到 4*nfiles+16，仍远低于「每 token 一次」的 1200+，两边都不会假红/假绿。
  limit=$((nfiles * 4 + 16))
  if [ "$rc" -ne 0 ]; then
    printf '  ✗ selfcheck path-ref-fork-count: 样本检查未通过 rc=%s（性能断言无效）\n' "$rc"
    fails=$((fails + 1)); return
  fi
  if [ "$calls" -gt "$limit" ]; then
    printf '  ✗ selfcheck path-ref-fork-count: 1200 个 token 触发了 %s 次外部进程（上限 %s）——行号剥离又回到逐 token 起进程\n' \
      "$calls" "$limit"
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck path-ref-fork-count: 1200 个 token 仅 %s 次外部进程（与 token 数无关）\n' "$calls"
}

check_secrets_allowlist() {
  local aux="$workdir/aux-secrets"
  mkdir -p "$aux/harness" "$aux/fixtures"
  cp -R "$KIT_ROOT/." "$aux/harness/"
  write_min_config "$aux" "secrets" 'HARNESS_SECRETS_ALLOW="fixtures/*"'
  printf '# 文档\n' > "$aux/AGENTS.md"
  # 关键字拆开拼：这段源码本身也在扫描范围内，写全会被自己的 SECRETS 命中。
  printf 'pass%s = "%s"\n' 'word' 'canary-not-a-real-secret' > "$aux/fixtures/fake.env"
  git -C "$aux" init -q
  git -C "$aux" -c user.name=canary -c user.email=canary@example.invalid add -A
  run_gate "$aux"
  if [ "$RC" -ne 0 ]; then
    printf '  ✗ selfcheck secrets-allowlist: 豁免路径仍报 SECRETS rc=%s\n%s\n' "$RC" "$OUT"
    fails=$((fails + 1)); return
  fi
  write_min_config "$aux" "secrets" 'HARNESS_SECRETS_ALLOW=""'
  run_gate "$aux"
  if [ "$RC" -ne 1 ] || ! printf '%s' "$OUT" | grep -qF "[SECRETS]"; then
    printf '  ✗ selfcheck secrets-allowlist: 去掉豁免后未报 SECRETS rc=%s\n%s\n' "$RC" "$OUT"
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck secrets-allowlist: 豁免生效、去掉豁免即红\n'
}

check_skill_ref_probe_config() {
  local aux="$workdir/aux-skillprobe"
  mkdir -p "$aux/meta"
  printf '## Skills\n\n| skill | 状态 | 说明 |\n| --- | --- | --- |\n| `real-skill` | 采用 | x |\n' > "$aux/meta/skills.md"
  printf '# 入口\n' > "$aux/ENTRY.md"
  if ! ( HARNESS_SKILL_DOC="meta/skills.md" HARNESS_SKILL_SECTION="Skills" \
         HARNESS_SKILL_ENTRY_DOCS="ENTRY.md" bash "$KIT_ROOT/canary/probes/SKILL-REF.sh" "$aux" ); then
    printf '  ✗ selfcheck skill-ref-probe: 探针未按配置路径注错\n'
    fails=$((fails + 1)); return
  fi
  if ! grep -qF 'canary-ghost' "$aux/meta/skills.md" || ! grep -qF 'canary-ghost' "$aux/ENTRY.md"; then
    printf '  ✗ selfcheck skill-ref-probe: 注错落点不是配置指定的文件\n'
    fails=$((fails + 1)); return
  fi
  printf '  ✓ selfcheck skill-ref-probe: 探针读取配置路径\n'
}

# EVIDENCE 的标题层级：起点是 h2–h3，h1 不算证据段。
# 0.3.3 把它写成 `##?`（h1–h2），`### 证据` 静默漏判。三种输入必须分别独立断言——
# 写进同一个文件时只要 h2 还命中整项就红，掉一档的回归会被掩盖。
evidence_level_ok() { # <aux> <#号串> <期望rc>
  local aux="$1" hashes="$2" want="$3"
  printf '# 症状\n\n只有症状。\n\n%s 证据\n\n- 查了日志，发现超时\n' "$hashes" > "$aux/notes/probe.md"
  run_gate "$aux"
  if [ "$RC" != "$want" ]; then
    printf '  ✗ selfcheck evidence-headings: `%s 证据` 期望 rc=%s，实得 rc=%s\n%s\n' "$hashes" "$want" "$RC" "$OUT"
    return 1
  fi
  if [ "$want" = 1 ] && ! printf '%s' "$OUT" | grep -qF '[EVIDENCE]'; then
    printf '  ✗ selfcheck evidence-headings: `%s 证据` rc=1 但输出缺 [EVIDENCE]\n%s\n' "$hashes" "$OUT"
    return 1
  fi
  return 0
}

check_evidence_heading_levels() {
  local aux="$workdir/aux-evidence" pair
  mkdir -p "$aux/harness" "$aux/notes"
  cp -R "$KIT_ROOT/." "$aux/harness/"
  # 配置校验要求入口文件存在（write_min_config 把 PROGRESS_FILE 指向它）。
  printf '# 入口\n' > "$aux/AGENTS.md"
  write_min_config "$aux" "evidence" 'HARNESS_EVIDENCE_GLOBS="notes/*.md"
HARNESS_EVIDENCE_SECTION="证据"
HARNESS_EVIDENCE_LABELS="log sql issue"'
  for pair in "##:1" "###:1" "#:0"; do
    if evidence_level_ok "$aux" "${pair%%:*}" "${pair#*:}"; then
      printf '  ✓ selfcheck evidence-headings: `%s 证据` rc=%s\n' "${pair%%:*}" "${pair#*:}"
    else
      fails=$((fails + 1))
    fi
  done
}

check_live_drift_fixture() {
  # LIVE-DRIFT 适配层正反样本（2026-12-31）：canary 沙箱连不到集群（run_gate 已强制
  # HARNESS_LIVE_DRIFT=off），这里用假 helm 垫片直接跑适配层，证明判定不是恒绿/恒红：
  # ① 本地 ${SC_NAME} 按 config env 渲染后与线上一致 → 绿；
  # ② 线上多出 --set 键 → 红且带 [LIVE-DRIFT] 与组件名；
  # ③ 登记基线后不再报红，但漂移消失后基线还在 → 红（反向棘轮）；
  # ④ 集群不可达：auto 跳过绿、required 红；off 对漂移也绿。
  local aux="$workdir/aux-livedrift" bin rc out ok=1
  bin="$aux/bin"
  rm -rf "$aux"; mkdir -p "$aux/components/demo" "$aux/bootstrap" "$aux/baselines" "$bin"
  printf 'ID=demo\nNAMESPACE=demo-ns\nHELM_CHART=demo/demo\nRELEASE=demo\n' > "$aux/components/demo/component.env"
  printf 'storage:\n  className: ${SC_NAME}\n  size: 1Gi\nimage:\n  tag: 1.0.0\n' > "$aux/components/demo/values.yaml"
  printf 'SC_NAME="openebs-lvm"\n' > "$aux/bootstrap/config.hosting.env"
  cat > "$aux/bin/helm" <<'HELM'
#!/usr/bin/env bash
case "$1 $2" in
  "list -A")
    if [ "${FAKE_HELM_DOWN:-0}" = 1 ]; then echo "cluster unreachable" >&2; exit 1; fi
    printf '[{"name":"demo","namespace":"demo-ns","chart":"demo-1.0.0","status":"deployed"}]\n' ;;
  "get values") cat "${FAKE_HELM_VALUES:?}" ;;
  *) echo "fake helm: unsupported $*" >&2; exit 2 ;;
esac
HELM
  chmod +x "$aux/bin/helm"
  printf '{"storage":{"className":"openebs-lvm","size":"1Gi"},"image":{"tag":"1.0.0"}}' > "$aux/live-ok.json"
  printf '{"storage":{"className":"openebs-lvm","size":"1Gi"},"image":{"tag":"1.0.0","pullPolicy":"Always"}}' > "$aux/live-drift.json"
  # live_drift_run <mode> <values文件> [down] → 全局 rc/out
  live_drift_run() {
    rc=0
    out=$(env HARNESS_REPO_ROOT="$aux" HARNESS_KIT="$KIT_ROOT" \
          HARNESS_LIVE_DRIFT="$1" HARNESS_LIVE_DRIFT_CONFIG_ENV="bootstrap/config.hosting.env" \
          HARNESS_LIVE_DRIFT_SKIP="" HARNESS_LIVE_DRIFT_BASELINE="baselines/live-drift.baseline.txt" \
          FAKE_HELM_VALUES="$2" FAKE_HELM_DOWN="${3:-0}" PATH="$bin:$PATH" \
          bash "$KIT_ROOT/adapters/live-drift.sh" 2>&1) || rc=$?
  }
  : > "$aux/baselines/live-drift.baseline.txt"
  live_drift_run auto "$aux/live-ok.json"
  [ "$rc" -eq 0 ] || { printf '  ✗ selfcheck live-drift: 一致样本被误杀 rc=%s\n%s\n' "$rc" "$out"; ok=0; }
  live_drift_run auto "$aux/live-drift.json"
  if [ "$rc" -ne 1 ] || ! printf '%s' "$out" | grep -qF "[LIVE-DRIFT]" || ! printf '%s' "$out" | grep -qF "demo"; then
    printf '  ✗ selfcheck live-drift: 线上多出键未报红 rc=%s\n%s\n' "$rc" "$out"; ok=0
  fi
  printf 'demo  # 已知漂移\n' > "$aux/baselines/live-drift.baseline.txt"
  live_drift_run auto "$aux/live-drift.json"
  [ "$rc" -eq 0 ] || { printf '  ✗ selfcheck live-drift: 基线条目未放行 rc=%s\n%s\n' "$rc" "$out"; ok=0; }
  live_drift_run auto "$aux/live-ok.json"
  if [ "$rc" -ne 1 ] || ! printf '%s' "$out" | grep -qF "[LIVE-DRIFT]"; then
    printf '  ✗ selfcheck live-drift: 基线反向棘轮未生效 rc=%s\n%s\n' "$rc" "$out"; ok=0
  fi
  : > "$aux/baselines/live-drift.baseline.txt"
  live_drift_run auto "$aux/live-ok.json" 1
  [ "$rc" -eq 0 ] || { printf '  ✗ selfcheck live-drift: 集群不可达时 auto 未跳过 rc=%s\n%s\n' "$rc" "$out"; ok=0; }
  live_drift_run required "$aux/live-ok.json" 1
  if [ "$rc" -ne 1 ] || ! printf '%s' "$out" | grep -qF "[LIVE-DRIFT]"; then
    printf '  ✗ selfcheck live-drift: 集群不可达时 required 未判红 rc=%s\n%s\n' "$rc" "$out"; ok=0
  fi
  live_drift_run off "$aux/live-drift.json"
  [ "$rc" -eq 0 ] || { printf '  ✗ selfcheck live-drift: off 未跳过 rc=%s\n%s\n' "$rc" "$out"; ok=0; }
  if [ "$ok" = 1 ]; then
    printf '  ✓ selfcheck live-drift: 渲染一致放行、线上多键判红、基线放行、基线棘轮与不可达/off 分支正确\n'
  else
    fails=$((fails + 1))
  fi
}

check_selfcheck_item_forms() {
  # 本仓适配回归（2026-12-24）：SELFCHECK 的「完成自检」条目接受 `- [x] ` 与普通 `- ` 两种写法。
  # 事故：决策 2026-12-08-tasks-status-over-checkbox.md 禁止 tasks/ 出现复选框（PROGRESS-SRC 会拦），
  # 而 kit 的 SELFCHECK 只认 `- [x]`，两条判定互斥、done 计划怎么写都违规（上一份靠 baselines 白名单绕过）。
  # 判定放宽之后必须重新证明「缺 —— 证据仍会红」，否则这条检查就成了恒绿。
  local aux="$workdir/aux-selfcheck" ok=1
  mkdir -p "$aux/harness" "$aux/tasks"
  cp -R "$KIT_ROOT/." "$aux/harness/"
  printf '# 入口\n' > "$aux/AGENTS.md"
  write_min_config "$aux" "selfcheck" 'HARNESS_SELFCHECK_GLOBS="tasks/*.md"
HARNESS_SELFCHECK_STATUS="^> \*\*Status\*\*: *\`done\`"
HARNESS_SELFCHECK_SECTION="完成自检"
HARNESS_SELFCHECK_SEPARATOR="——"'
  # (1) 普通列表条目 + 带证据 → 绿（本仓 tasks/ 的真实写法）
  printf '# t\n\n> **Status**: `done`\n\n## 完成自检\n\n- 跑了门禁 —— harness 16/16 通过\n' \
    > "$aux/tasks/ok.md"
  run_gate "$aux"
  if [ "$RC" -ne 0 ]; then
    printf '  ✗ selfcheck selfcheck-forms: 带证据的普通列表条目被误杀 rc=%s\n%s\n' "$RC" "$OUT"
    ok=0
  fi
  # (2) 同写法但缺 `—— 证据` → 必须红（放宽不能变成恒绿）
  printf '# t\n\n> **Status**: `done`\n\n## 完成自检\n\n- 跑了门禁\n' > "$aux/tasks/bad.md"
  run_gate "$aux"
  if [ "$RC" -ne 1 ] || ! printf '%s' "$OUT" | grep -qF "[SELFCHECK]"; then
    printf '  ✗ selfcheck selfcheck-forms: 普通列表条目缺证据未拦住 rc=%s\n%s\n' "$RC" "$OUT"
    ok=0
  fi
  [ "$ok" = 1 ] && printf '  ✓ selfcheck selfcheck-forms: 普通列表条目带证据放行、缺证据仍红\n'
  [ "$ok" = 1 ] || fails=$((fails + 1))
}

echo "canary: 构建模板沙箱"
t0=$SECONDS
build_template
tpl_secs=$((SECONDS - t0))
probe "clean-template" 0 ""
check_hook_git_dir
check_template_mirror
check_probe_isolation
check_gitleaks_copy
check_single_file_doc_root
check_external_paths
check_relative_parent_link_mirror
check_path_ref_patterns
check_path_ref_line_forms
check_path_ref_no_per_token_fork
check_secrets_allowlist
check_skill_ref_probe_config
check_evidence_heading_levels
check_selfcheck_item_forms
check_live_drift_fixture

declared_tags=""
for f in "$KIT_ROOT"/checks/*.sh; do
  [ -f "$f" ] || continue
  id=$(h_check_meta "$f" id)
  tag=$(h_check_meta "$f" tag)
  h_check_enabled "$id" "$tag" || continue
  declared_tags="${declared_tags}${tag}"$'\n'
  if [ -f "$KIT_ROOT/canary/probes/$tag.sh" ]; then
    queue_probe "mut-$tag" 1 "$tag" "$KIT_ROOT/canary/probes/$tag.sh"
  fi
done

# ── 正样本：新增检查必须同时证明「不误杀」 ──────────────────────────
# 只证明会红不够：判定写宽了（例如把合规文档也算违规）同样会让门禁失效——
# 受害者会去改基线或关检查，而不是修判定。新增判定一律补一正一反。
POSITIVE_TAGS="AFFECTS INDEX-LINE FORMAT EVIDENCE RETIRED SELFCHECK"
for tag in $POSITIVE_TAGS; do
  [ -f "$KIT_ROOT/canary/positives/$tag.sh" ] && \
    queue_probe "ok-$tag" 0 "" "$KIT_ROOT/canary/positives/$tag.sh"
done
run_queue

# ── 元断言：tag ↔ 探针双向覆盖 ────────────────────────────────────
missing=""
while IFS= read -r tag; do
  [ -z "$tag" ] && continue
  [ -f "$KIT_ROOT/canary/probes/$tag.sh" ] || missing="${missing}${tag}"$'\n'
done <<< "$declared_tags"
if [ -n "$missing" ]; then
  printf '  ✗ 以下启用 tag 没有探针（从未被证明会拦）：\n%s\n' "$(printf '%s' "$missing" | sed 's/^/      /')"
  fails=$((fails + 1))
else
  printf '  ✓ tag 覆盖：%s 个启用 tag 均有探针\n' "$(printf '%s\n' "$declared_tags" | grep -c .)"
fi

missing_pos=""
for tag in $POSITIVE_TAGS; do
  [ -f "$KIT_ROOT/canary/positives/$tag.sh" ] || missing_pos="${missing_pos}${tag}"$'\n'
done
if [ -n "$missing_pos" ]; then
  printf '  ✗ 以下 tag 要求正样本但没有（只证会红、没证不误杀）：\n%s\n' "$(printf '%s' "$missing_pos" | sed 's/^/      /')"
  fails=$((fails + 1))
fi

# 检查可能被 HARNESS_DISABLED_CHECKS 关掉——这类探针不算孤儿；
# 只有「检查已被删除/改名」才要报。
all_tags=""
for f in "$KIT_ROOT"/checks/*.sh; do
  [ -f "$f" ] || continue
  all_tags="${all_tags}$(h_check_meta "$f" tag)"$'\n'
done
stray=""
for p in "$KIT_ROOT"/canary/probes/*.sh; do
  [ -f "$p" ] || continue
  tag=$(basename "$p" .sh)
  printf '%s\n' "$all_tags" | grep -qxF "$tag" || stray="${stray}${tag}"$'\n'
done
if [ -n "$stray" ]; then
  printf '  ✗ 以下探针没有对应的检查（检查被删/改名后探针没跟着清）：\n%s\n' "$(printf '%s' "$stray" | sed 's/^/      /')"
  fails=$((fails + 1))
fi

echo
probe_copy=0
probe_gate=0
if ls "$workdir"/results/*.timing >/dev/null 2>&1; then
  probe_copy=$(cat "$workdir"/results/*.timing | awk -F'\t' '{c += $1} END {print c + 0}')
  probe_gate=$(cat "$workdir"/results/*.timing | awk -F'\t' '{g += $2} END {print g + 0}')
fi
printf 'canary 耗时：模板 %ss，总计 %ss（各探针沙箱合计 %ss，门禁合计 %ss）\n' \
  "$tpl_secs" "$((SECONDS - t_start))" "$probe_copy" "$probe_gate"
if [ "$fails" -gt 0 ]; then
  printf 'verify-canary: FAIL（%d 个问题，%d 个探针）\n' "$fails" "$probes"
  exit 1
fi
printf 'verify-canary: OK（%d 探针全过：干净沙箱绿 + 各类注错被拦且 tag 正确）\n' "$probes"
