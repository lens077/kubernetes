#!/usr/bin/env bash
# id: live-drift
# tag: LIVE-DRIFT
# desc: 仓库管理的 Helm release 线上实配必须等于本地 values.yaml 的渲染结果（本地配置是唯一真相源）
# config: HARNESS_LIVE_DRIFT HARNESS_LIVE_DRIFT_CONFIG_ENV HARNESS_LIVE_DRIFT_SKIP HARNESS_LIVE_DRIFT_BASELINE
# fast: 1
#
# 触发事故（2026-12-31）：当天多次「只改线上、不落本地」——vector 用 helm upgrade --set
# 临时覆盖 image/tolerations、CiliumNetworkPolicy 只 kubectl apply 进集群。下次别人或
# 脚本按本地文件 apply 会把线上改动冲掉，或者仓库永远描述不出线上真实状态。
# 用户约定：本地对应的配置文件是唯一真相源；改线上配置必须先改本地配置文件，再应用它。
# 判据：线上实配 ≠ 本地渲染 = 漂移 = 红。
#
# 判定范围：
#   - 遍历 components/*/component.env 声明了 HELM_CHART 的组件；集群里存在同
#     namespace/name 的 Helm release 时，比对 `helm get values -o json`（user-supplied
#     values）与本地 components/<组件>/values.yaml 经 render_tpl 同规则（config env +
#     component.env 的 ${VAR} 替换）渲染后的字典。值与类型必须严格相等。
#   - 组件不在集群部署（迁到云主机/未安装）→ 跳过；install.sh 会另外 `-f "$dyn"`
#     动态拼值（依赖集群里装了哪些后端）的组件在 HARNESS_LIVE_DRIFT_SKIP。
#   - 不比对 chart 版本与非 Helm 对象（ConfigMap/CRD/CNP 等）：来源不在本仓或需要
#     逐对象登记本地映射，见 harness/docs/adaptation-k8s.md「LIVE-DRIFT」节。
#   - 已知存量漂移登记在 HARNESS_LIVE_DRIFT_BASELINE（反向棘轮：回写/修复后必须删行）。
#
# 模式（HARNESS_LIVE_DRIFT）：
#   auto（默认）—— helm 不存在或集群不可达时跳过（CI / 离线不误红）
#   required     —— 同样情况判红（离线工作要显式 off）
#   off          —— 直接跳过（canary 沙箱隔离用）

. "$HARNESS_KIT/lib/util.sh"
H_FAILS=0
# 常规由 runner 传入 REPO_ROOT；canary 自检直接调用适配层时只给 HARNESS_REPO_ROOT，
# 且在 canary 进程里 REPO_ROOT 已被导出为宿主仓——优先 HARNESS_REPO_ROOT 才不会读错基线。
repo_root=${HARNESS_REPO_ROOT:-${REPO_ROOT:-$PWD}}

mode=${HARNESS_LIVE_DRIFT:-auto}
case "$mode" in
  off)
    h_pass "HARNESS_LIVE_DRIFT=off，跳过线上漂移检查"
    exit 0 ;;
  auto|required) ;;
  *)
    h_fail LIVE-DRIFT "HARNESS_LIVE_DRIFT 只能是 auto / required / off（当前：$mode）"
    exit 1 ;;
esac

# 无法执行时的统一出口：required 判红，auto 视为跳过（h_pass 在 rc=0 时不显示，属于
# 有意的静默；需要强制时把模式设成 required）。
unreachable() {
  if [ "$mode" = required ]; then
    h_fail LIVE-DRIFT "线上漂移检查无法执行（required）：$1"
    return 1
  fi
  h_pass "跳过线上漂移检查（$1；HARNESS_LIVE_DRIFT=auto）"
  return 0
}

if ! command -v helm >/dev/null 2>&1; then
  unreachable "未找到 helm" || exit 1
  exit 0
fi
if ! command -v python3 >/dev/null 2>&1; then
  h_fail LIVE-DRIFT "缺少 python3，无法解析 values.yaml 比对线上漂移"
  exit 1
fi
# helm list -A 一次就 3s 上下，直接复用给 python；连不上只在这里探一次。
live_file=$(mktemp "${TMPDIR:-/tmp}/live-drift-list.XXXXXX") || { h_fail LIVE-DRIFT "无法创建临时文件"; exit 1; }
if ! helm list -A -o json > "$live_file" 2>/dev/null; then
  rm -f "$live_file"
  unreachable "helm 连不上集群（kubeconfig 不可用？离线可设 HARNESS_LIVE_DRIFT=off）" || exit 1
  exit 0
fi

# 判定在 python 里做（YAML 解析 + 占位符渲染 + 严格深比较），每条问题一行回传。
out=$(python3 - "$repo_root" "${HARNESS_LIVE_DRIFT_CONFIG_ENV:-bootstrap/config.hosting.env}" \
        "${HARNESS_LIVE_DRIFT_SKIP:-}" "${HARNESS_LIVE_DRIFT_BASELINE:-baselines/live-drift.baseline.txt}" \
        "$live_file" <<'PY'
import glob, json, os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

repo, cfg_rel, skip_raw, baseline_rel, live_file = sys.argv[1:6]
skip = set(skip_raw.split())

try:
    import yaml
except Exception:
    print("python3 缺少 PyYAML，无法解析本地 values.yaml")
    sys.exit(0)


def parse_env(path):
    """解析 config.env / component.env 里的 KEY=VALUE；只用于 ${VAR} 占位符替换。"""
    env = {}
    if not os.path.exists(path):
        return env
    for line in open(path, encoding="utf-8", errors="replace"):
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        m = re.match(r"(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)$", s)
        if not m:
            continue
        key, raw = m.group(1), m.group(2).strip()
        if raw[:1] in ("'", '"'):
            q = raw[0]
            end = raw.find(q, 1)
            val = raw[1:end] if end > 0 else raw[1:]
        else:
            val = re.sub(r"\s+#.*$", "", raw).strip()
        env[key] = val
    return env


def render(text, env):
    def sub(m):
        k = m.group(1)
        return env[k] if k in env else m.group(0)
    return re.sub(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", sub, text)


def strict_eq(a, b):
    # bool 与 int 在 Python 里 True == 1，必须排除；数字之间允许 int/float 等价。
    if isinstance(a, bool) or isinstance(b, bool):
        return a is b
    if isinstance(a, dict) and isinstance(b, dict):
        return set(a) == set(b) and all(strict_eq(a[k], b[k]) for k in a)
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(strict_eq(x, y) for x, y in zip(a, b))
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return float(a) == float(b)
    return type(a) is type(b) and a == b


def diff_hint(local, live):
    if not isinstance(local, dict) or not isinstance(live, dict):
        return "本地/线上顶层类型不同"
    bits = []
    only_live = sorted(str(k) for k in set(live) - set(local))
    only_local = sorted(str(k) for k in set(local) - set(live))
    changed = sorted(str(k) for k in set(local) & set(live) if not strict_eq(local[k], live[k]))
    if only_live:
        bits.append("线上多出键: " + ", ".join(only_live))
    if only_local:
        bits.append("本地多出键: " + ", ".join(only_local))
    if changed:
        bits.append("值不一致键: " + ", ".join(changed))
    return "；".join(bits) if bits else "字段值不一致"


base_env = parse_env(os.path.join(repo, cfg_rel))

try:
    live_list = json.load(open(live_file, encoding="utf-8")) or []
except Exception as e:
    print(f"helm list -A 输出无法解析（{e}）")
    sys.exit(0)
live_index = {(r.get("namespace"), r.get("name")): r for r in live_list if isinstance(r, dict)}

baseline = set()
bpath = os.path.join(repo, baseline_rel)
if os.path.exists(bpath):
    for line in open(bpath, encoding="utf-8", errors="replace"):
        line = line.split("#", 1)[0].strip()
        if line:
            baseline.add(line.split()[0])

problems = []
drifted = set()
pending = []   # (comp, ns, rel, local, problem_or_None)

for ce in sorted(glob.glob(os.path.join(repo, "components", "*", "component.env"))):
    comp_dir = os.path.dirname(ce)
    comp = os.path.basename(comp_dir)
    meta = parse_env(ce)
    if not meta.get("HELM_CHART"):
        continue                      # 纯清单/主机组件，不走 Helm
    if comp in skip:
        continue
    cid = meta.get("ID") or comp
    ns = meta.get("NAMESPACE", "")
    rel = meta.get("RELEASE") or cid
    if not ns or (ns, rel) not in live_index:
        continue                      # 集群里没部署这个 release，无线上实配可比

    env = dict(base_env)
    env.update(meta)
    env["ID"] = cid
    env["NAMESPACE"] = ns
    env["RELEASE"] = rel
    env["HOSTNAME"] = meta.get("HOSTNAME") or f"{cid}.{env.get('CLUSTER_DOMAIN', 'dev.test')}"

    vpath = os.path.join(comp_dir, "values.yaml")
    text = open(vpath, encoding="utf-8", errors="replace").read() if os.path.exists(vpath) else ""
    rendered = render(text, env)
    leftover = sorted(set(re.findall(r"\$\{([A-Za-z_][A-Za-z0-9_]*)\}", rendered)))
    if leftover:
        pending.append((comp, ns, rel, None,
                        f"{comp}（{ns}/{rel}）本地 values.yaml 渲染后仍有未替换占位符: "
                        + ", ".join("${" + x + "}" for x in leftover)
                        + f" —— 检查 {cfg_rel} / component.env 是否提供这些变量"))
        continue
    try:
        local = yaml.safe_load(rendered) or {}
    except Exception as e:
        pending.append((comp, ns, rel, None, f"{comp}（{ns}/{rel}）本地 values.yaml 解析失败: {e}"))
        continue
    pending.append((comp, ns, rel, local, None))


def fetch_live(item):
    comp, ns, rel, _local, _err = item
    proc = subprocess.run(
        ["helm", "get", "values", rel, "-n", ns, "-o", "json"], capture_output=True, text=True)
    if proc.returncode != 0:
        return None, f"{comp}（{ns}/{rel}）helm get values 失败: {proc.stderr.strip()[:200]}"
    try:
        return json.loads(proc.stdout or "null") or {}, None
    except Exception as e:
        return None, f"{comp}（{ns}/{rel}）helm get values 输出无法解析: {e}"


# 16 个 release 串行 helm get values ≈ 8s；并行拉取后仍按组件名顺序出结果。
with ThreadPoolExecutor(max_workers=8) as pool:
    fetched = list(pool.map(fetch_live, pending))

for (comp, ns, rel, local, err), (live, ferr) in zip(pending, fetched):
    if err:
        problems.append(err)
        continue
    if ferr:
        problems.append(ferr)
        continue
    if strict_eq(local, live):
        continue
    drifted.add(comp)
    if comp in baseline:
        continue                      # 已登记的存量漂移，不算新增失败
    problems.append(
        f"{comp}（{ns}/{rel}）线上 Helm 实配 ≠ 本地 components/{comp}/values.yaml"
        f"（{diff_hint(local, live)}）。先改本地 values.yaml 再 bash components/{comp}/install.sh；"
        f"若线上改动才是目标状态就回写本地；禁止只改线上不回写本地")

for stale in sorted(baseline - drifted):
    problems.append(
        f"基线 {baseline_rel} 里的 {stale} 已不再漂移（或组件未部署/在跳过名单），请删除该行（反向棘轮）")

for p in problems:
    print(p)
PY
) || { rm -f "$live_file"; h_fail LIVE-DRIFT "漂移比对脚本异常退出"; exit 1; }
rm -f "$live_file"

while IFS= read -r line; do
  [ -z "$line" ] && continue
  h_fail LIVE-DRIFT "$line"
done <<< "$out"

[ "$H_FAILS" -eq 0 ] && h_pass "线上 Helm release 实配与本地 values.yaml 一致（或无可比对象）"
[ "$H_FAILS" -eq 0 ]
