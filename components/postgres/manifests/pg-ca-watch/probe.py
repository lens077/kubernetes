#!/usr/bin/env python3
"""pg-main CA 到期与消费方漂移探针（每 23h 一次全量比对）。

真相源：
  - CNPG Cluster.status.certificates.expirations.pg-main-ca（权威到期时间）
  - Secret postgresql/pg-main-ca 的 ca.crt（权威 CA 指纹）
  - 5 个硬编码 CA 的 Secret + Config Center prod 环境 10 服务的 bootstrap.yaml

周期 semantics：CronJob 用 "0 */23 * * *" 触发（00:00 与 23:00 UTC），脚本用
pg_main_ca_last_full_check_timestamp_seconds 做 22h 门闩，因此**实际全量比对严格
每 23h 一次**，不会在 1h 后的冗余触发里重复扫描；每次触发都推 run 指标维持死人开关。

输出 4 条 Prometheus 指标到 VictoriaMetrics：
  pg_main_ca_expiry_remaining_seconds         CA 剩余秒数
  pg_main_ca_drift_count                      仍持旧 CA 的消费方处数
  pg_main_ca_probe_run_timestamp_seconds      探针心跳（死人开关）
  pg_main_ca_last_full_check_timestamp_seconds 上次全量比对时间（23h 门闩）
"""
import base64
import hashlib
import json
import os
import re
import ssl
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

CLUSTER = "pg-main"
NS = "postgresql"
VM_URL = os.environ.get("VM_URL", "").rstrip("/")
CC_URL = os.environ.get("CC_URL", "http://config-center.config-center.svc.cluster.local:30010").rstrip("/")
CC_TOKEN_FILE = os.environ.get("CC_TOKEN_FILE", "/etc/pg-ca-watch/cc-token")
GATE_SECONDS = int(os.environ.get("FULL_CHECK_GATE_SECONDS", "79200"))  # 22h

SA_DIR = "/var/run/secrets/kubernetes.io/serviceaccount"
K8S_HOST = os.environ.get("KUBERNETES_SERVICE_HOST")
K8S_PORT = os.environ.get("KUBERNETES_SERVICE_PORT")

# 本次事故盘点出的 5 处硬编码 CA（namespace, secret, key）
PINNED_SECRETS = [
    ("config-center", "config-center-bootstrap", "config.yaml"),
    ("ecommerce", "ecommerce-db-migrate", "ca.crt"),
    ("ecommerce", "ecommerce-db-migrate-prod", "ca.crt"),
    ("gorse", "gorse-ca", "pg-ca.crt"),
    ("virgo", "virgo-pg-ca", "ca.crt"),
]

# Config Center prod 环境 10 个业务服务（ecommerce-config-source-prod 指向此环境）
CC_SERVICES = [
    "address", "behavior", "cart", "inventory", "merchant",
    "order", "payment", "product", "search", "user",
]
CC_ENV = "prod"
CC_KEY = "bootstrap.yaml"

CERT_RE = re.compile(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", re.S)


def kube_request(method, path, body=None, content_type="application/json"):
    token = open(os.path.join(SA_DIR, "token"), encoding="utf-8").read().strip()
    ctx = ssl.create_default_context(cafile=os.path.join(SA_DIR, "ca.crt"))
    url = f"https://{K8S_HOST}:{K8S_PORT}{path}"
    data = json.dumps(body).encode() if body is not None else None
    headers = {"Authorization": f"Bearer {token}"}
    if data is not None:
        headers["Content-Type"] = content_type
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, context=ctx, timeout=30) as resp:
        raw = resp.read().decode()
        return json.loads(raw) if raw else {}


def kube_get(path):
    return kube_request("GET", path)


def kube_patch(path, body):
    return kube_request("PATCH", path, body, "application/merge-patch+json")


def vm_query(expr):
    url = VM_URL + "/api/v1/query?" + urllib.parse.urlencode({"query": expr})
    with urllib.request.urlopen(url, timeout=20) as resp:
        return json.load(resp)


def vm_query_scalar(expr):
    try:
        res = vm_query(expr).get("data", {}).get("result", [])
        return float(res[0]["value"][1]) if res else 0.0
    except (ValueError, IndexError, KeyError, urllib.error.URLError):
        return 0.0


def vm_push(lines):
    body = ("\n".join(lines) + "\n").encode()
    req = urllib.request.Request(
        VM_URL + "/api/v1/import/prometheus",
        data=body,
        headers={"Content-Type": "text/plain"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        resp.read()


def normalize_pem(block):
    return "\n".join(line.strip() for line in block.strip().splitlines()) + "\n"


def extract_certs(text):
    return [normalize_pem(m.group(0)) for m in CERT_RE.finditer(text)]


def pem_sha256(pem):
    return hashlib.sha256(pem.encode("ascii")).hexdigest()


def secret_value(ns, name, key):
    sec = kube_get(f"/api/v1/namespaces/{ns}/secrets/{name}")
    return base64.b64decode(sec["data"][key]).decode("utf-8")


def cc_headers():
    # 优先读挂载文件；未挂载时经 RBAC 直接读 config-center 命名空间的 operator token，
    # 避免把凭据复制到 postgresql 命名空间（单一凭据源）。
    if os.path.isfile(CC_TOKEN_FILE):
        token = open(CC_TOKEN_FILE, encoding="utf-8").read().strip()
    else:
        sec = kube_get("/api/v1/namespaces/config-center/secrets/config-center-operator-prod")
        token = base64.b64decode(sec["data"]["token"]).decode("utf-8").strip()
    return {
        "Content-Type": "application/json",
        "x-config-center-service-token": token,
        "x-config-center-client-name": "pg-ca-watch",
    }


def cc_rpc(method, body):
    req = urllib.request.Request(
        f"{CC_URL}/config.v1.ConfigService/{method}",
        data=json.dumps(body).encode(),
        headers=cc_headers(),
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        out = json.loads(resp.read().decode() or "{}")
    if isinstance(out, dict) and out.get("code") is not None:
        raise RuntimeError(f"{method}: {out.get('code')}: {out.get('message')}")
    return out


def cc_get_value(service):
    out = cc_rpc("GetKey", {"namespace": service, "environment": CC_ENV, "key": CC_KEY})
    return out["entry"].get("value") or ""


def parse_cnpg_expiry(text):
    # CNPG 形如 "2027-03-13 13:19:53 +0000 UTC"
    return datetime.fromisoformat(text[:19] + "+00:00").timestamp()


def scan(expected_fp):
    drift = []
    for ns, name, key in PINNED_SECRETS:
        try:
            certs = extract_certs(secret_value(ns, name, key))
        except Exception as e:
            drift.append({"source": f"secret:{ns}/{name}:{key}", "reason": f"read-error: {e}"})
            continue
        if expected_fp not in {pem_sha256(c) for c in certs}:
            drift.append({"source": f"secret:{ns}/{name}:{key}", "reason": "stale-ca"})
    for svc in CC_SERVICES:
        try:
            text = cc_get_value(svc)
            m = re.search(
                r"(?m)^[ \t]+ca_pem:\s*\|[-+]?\s*\n"
                r"((?:[ \t]+.*\n)*?[ \t]*-----END CERTIFICATE-----\s*\n)",
                text,
            )
            pem = normalize_pem(m.group(1)) if m else ""
            fp = pem_sha256(pem) if pem else ""
        except Exception as e:
            drift.append({"source": f"cc:{CC_ENV}/{svc}/{CC_KEY}", "reason": f"read-error: {e}"})
            continue
        if fp != expected_fp:
            drift.append({"source": f"cc:{CC_ENV}/{svc}/{CC_KEY}", "reason": "stale-ca"})
    return drift


def main():
    if not VM_URL:
        raise SystemExit("VM_URL not set")
    now = int(time.time())
    now_ms = now * 1000
    labels = f'cluster="{CLUSTER}"'

    last_full = vm_query_scalar(f"pg_main_ca_last_full_check_timestamp_seconds{{{labels}}}")
    if now - last_full < GATE_SECONDS:
        vm_push([f"pg_main_ca_probe_run_timestamp_seconds{{{labels}}} {now} {now_ms}"])
        print(json.dumps({"status": "skip", "last_full_check": int(last_full), "now": now}, ensure_ascii=False))
        return

    cluster = kube_get(f"/apis/postgresql.cnpg.io/v1/namespaces/{NS}/clusters/{CLUSTER}")
    expiry_text = cluster["status"]["certificates"]["expirations"]["pg-main-ca"]
    remaining = max(0.0, parse_cnpg_expiry(expiry_text) - now)

    ca_pem = normalize_pem(secret_value(NS, "pg-main-ca", "ca.crt"))
    expected_fp = pem_sha256(ca_pem)
    drift = scan(expected_fp)

    lines = [
        f"pg_main_ca_expiry_remaining_seconds{{{labels}}} {int(remaining)} {now_ms}",
        f"pg_main_ca_drift_count{{{labels}}} {len(drift)} {now_ms}",
        f"pg_main_ca_probe_run_timestamp_seconds{{{labels}}} {now} {now_ms}",
        f"pg_main_ca_last_full_check_timestamp_seconds{{{labels}}} {now} {now_ms}",
    ]
    vm_push(lines)
    print(json.dumps({
        "status": "ok",
        "expiry": expiry_text,
        "remaining_days": round(remaining / 86400, 1),
        "expected_ca_sha256": expected_fp,
        "drift_count": len(drift),
        "drift": drift,
    }, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
