#!/usr/bin/env bash
# =============================================================================
# pg-ca-sync.sh —— 期一：CNPG pg-main CA 轮换后的幂等同步脚本（人工确认执行）
#
# 运行位置：k1（bash >= 4.2，kubectl 可用，/root/kubernetes/tools/config-center-harvest.sh 存在）
#   bash tools/pg-ca-sync.sh --dry-run    # 只读：报告漂移处数与备份位置
#   bash tools/pg-ca-sync.sh              # 备份 -> 替换 5 Secret -> 重启 3 消费方 -> harvest --env prod
#
# 设计纪律（2026-12-23 事故复盘）：
#   - 权威 CA 只取 postgresql/pg-main-ca:ca.crt，绝不硬编码指纹；
#   - 业务配置在 Config Center prod 环境，harvest 必须显式 --env prod，
#     operator token 按环境收窄（config-center/config-center-operator-prod:token）；
#   - config.yaml 的注释与 redis CA（my-global-root-ca）原样保留，只替换第一个证书块；
#   - 写前整份 Secret 备份到 ~/.workbuddy/pg-ca-backup-<ts>/，0600。
# =============================================================================
set -Eeuo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." & pwd)"
DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

BACKUP_DIR="${PG_CA_BACKUP_DIR:-$HOME/.workbuddy/pg-ca-backup-$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

echo "[pg-ca-sync] 备份目录: $BACKUP_DIR"
kubectl -n postgresql get secret pg-main-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > "$BACKUP_DIR/pg-ca-new.crt"

# 5 处硬编码 CA 的 Secret（namespace/name/key）
SECRETS=(
  "config-center/config-center-bootstrap/config.yaml"
  "ecommerce/ecommerce-db-migrate/ca.crt"
  "ecommerce/ecommerce-db-migrate-prod/ca.crt"
  "gorse/gorse-ca/pg-ca.crt"
  "virgo/virgo-pg-ca/ca.crt"
)
BACKUPS=(
  "config-center-bootstrap.json"
  "ecommerce-db-migrate.json"
  "ecommerce-db-migrate-prod.json"
  "gorse-ca.json"
  "virgo-pg-ca.json"
)

for i in "${!SECRETS[@]}"; do
  IFS='/' read -r ns name key <<<"${SECRETS[$i]}"
  kubectl -n "$ns" get secret "$name" -o json > "$BACKUP_DIR/${BACKUPS[$i]}"
  chmod 600 "$BACKUP_DIR/${BACKUPS[$i]}"
done

if [[ $DRY_RUN -eq 1 ]]; then
  echo "[pg-ca-sync] dry-run: 已备份 5 个 Secret，未写入集群。可用下条命令查看漂移："
  echo "  cd $REPO_ROOT && bash tools/config-center-harvest.sh --env prod --dry-run"
  exit 0
fi

# 精确替换每个 Secret 中第一个证书块（保留 YAML 注释/缩进与其他 key）
python3 - "$BACKUP_DIR" "${SECRETS[@]}" <<'PY'
import base64, json, re, subprocess, sys
from pathlib import Path

backup_dir = Path(sys.argv[1])
specs = sys.argv[2:]
new_pem = (backup_dir / "pg-ca-new.crt").read_text().strip()
CERT_RE = re.compile(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", re.S)

def normalize(block):
    return "\n".join(line.strip() for line in block.strip().splitlines()) + "\n"

def replace_first(text):
    # 只判断并替换第一个证书块；后续块(redis 的 my-global-root-ca)一律原样保留
    lines = text.splitlines(keepends=True)
    out, i, first_seen, replaced = [], 0, False, False
    while i < len(lines):
        m = re.match(r"^([ \t]*)-----BEGIN CERTIFICATE-----\s*$", lines[i])
        if not m:
            out.append(lines[i]); i += 1; continue
        indent, j = m.group(1), i + 1
        while j < len(lines) and "-----END CERTIFICATE-----" not in lines[j]:
            j += 1
        if j >= len(lines):
            out.append(lines[i]); i += 1; continue
        if not first_seen:
            first_seen = True
            bare = normalize("".join(lines[i:j + 1]))
            if normalize(new_pem) != bare:
                out.append("".join(indent + l + "\n" for l in new_pem.splitlines()))
                replaced = True
                i = j + 1
                continue
        out.extend(lines[i:j + 1]); i = j + 1
    return "".join(out), replaced

for idx, spec in enumerate(specs):
    ns, name, key = spec.split("/", 2)
    obj = json.loads((backup_dir / [
        "config-center-bootstrap.json", "ecommerce-db-migrate.json",
        "ecommerce-db-migrate-prod.json", "gorse-ca.json", "virgo-pg-ca.json",
    ][idx]).read_text())
    old = base64.b64decode(obj["data"][key]).decode("utf-8")
    new_text, ok = replace_first(old)
    manifest = {
        "apiVersion": "v1", "kind": "Secret",
        "metadata": {"name": name, "namespace": ns},
        "type": obj.get("type", "Opaque"),
        "data": dict(obj["data"]),
    }
    if ok:
        manifest["data"][key] = base64.b64encode(new_text.encode("utf-8")).decode("ascii")
    r = subprocess.run(["kubectl", "apply", "-f", "-"], input=json.dumps(manifest),
                       text=True, capture_output=True)
    if r.returncode != 0:
        print(r.stderr, file=sys.stderr); sys.exit(r.returncode)
    print(f"[pg-ca-sync] {ns}/{name}:{key} {'patched' if ok else 'already-current'}")
PY

echo "[pg-ca-sync] 重启直接消费方..."
kubectl -n config-center rollout restart deploy/config-center
kubectl -n gorse rollout restart deploy/gorse-master
kubectl -n virgo rollout restart deploy/virgo-auth
for ns in config-center gorse virgo; do
  kubectl -n "$ns" rollout status deploy/$(kubectl -n "$ns" get deploy -o jsonpath='{.items[0].metadata.name}') --timeout=180s
done

echo "[pg-ca-sync] 刷新 Config Center prod 环境 10 个服务..."
ADMIN_TOKEN_SECRET=config-center/config-center-operator-prod:token \
  bash "$REPO_ROOT/tools/config-center-harvest.sh" --env prod

echo "[pg-ca-sync] 验证（比对备份中的旧 CA 指纹，不硬编码）..."
left=$(kubectl get secret,configmap -A -o json | python3 - "$BACKUP_DIR" <<'PY'
import base64, hashlib, json, re, sys
from pathlib import Path
bdir = Path(sys.argv[1])
new_pem = "\n".join(l.strip() for l in (bdir / "pg-ca-new.crt").read_text().strip().splitlines()) + "\n"
new_fp = hashlib.sha256(new_pem.encode()).hexdigest()
old_fps = set()
for p in bdir.glob("*.json"):
    obj = json.loads(p.read_text())
    for v in obj.get("data", {}).values():
        try: text = base64.b64decode(v).decode("utf-8")
        except UnicodeDecodeError: continue
        for m in re.finditer(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", text, re.S):
            pem = "\n".join(l.strip() for l in m.group(0).strip().splitlines()) + "\n"
            fp = hashlib.sha256(pem.encode()).hexdigest()
            if fp != new_fp: old_fps.add(fp)
d = json.load(sys.stdin)
n = 0
for it in d["items"]:
    for v in it.get("data", {}).values():
        try: text = base64.b64decode(v).decode("utf-8", "ignore")
        except UnicodeDecodeError: continue
        for m in re.finditer(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", text, re.S):
            pem = "\n".join(l.strip() for l in m.group(0).strip().splitlines()) + "\n"
            if hashlib.sha256(pem.encode()).hexdigest() in old_fps: n += 1
print(n)
PY
)
echo "[pg-ca-sync] 旧 CA 残留数: $left"
curl -fsS -o /dev/null -w '[pg-ca-sync] config-api/healthz: %{http_code}\n' \
  --connect-timeout 8 --max-time 15 https://config-api.apikv.com/healthz
echo "[pg-ca-sync] 完成；备份保留在 $BACKUP_DIR"
