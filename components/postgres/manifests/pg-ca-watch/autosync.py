#!/usr/bin/env python3
"""pg-main CA 轮换后的全自动同步控制器（期二，复用 probe.py 的只读能力）。

仅在以下四道闸门全部满足时执行写操作：
  1. 探针本轮检测到漂移（drift > 0）
  2. 过去 48h 内漂移连续出现 >= 2 轮，且跨度 >= 20h（对应每 23h 比对的连续两轮）
  3. 新 CA 剩余有效期 > 20 天（AUTOSYNC_MIN_REMAINING_DAYS，默认 20）
  4. CNPG Cluster.status.phase == "Cluster in healthy state"

执行前把 5 个 Secret 与 10 个 Config Center 键的原值全部备份在内存；
任一步失败即按相反顺序回滚并重新触发滚动，同时推 autosync 失败/回滚指标
（由 vmalert 的 PGMainCAAutosyncFailed 告警）。
"""
import base64
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import probe  # noqa: E402

CLUSTER = probe.CLUSTER
NS = probe.NS
VM_URL = probe.VM_URL
MIN_REMAINING_DAYS = float(os.environ.get("AUTOSYNC_MIN_REMAINING_DAYS", "20"))
ROLLOUT_TIMEOUT = int(os.environ.get("ROLLOUT_TIMEOUT_SECONDS", "600"))

DEPLOYMENTS = [
    ("config-center", "config-center"),
    ("gorse", "gorse-master"),
    ("virgo", "virgo-auth"),
    ("ecommerce", "ecommerce-address-deploy"),
    ("ecommerce", "ecommerce-behavior-deploy"),
    ("ecommerce", "ecommerce-cart-deploy"),
    ("ecommerce", "ecommerce-inventory-deploy"),
    ("ecommerce", "ecommerce-merchant-deploy"),
    ("ecommerce", "ecommerce-order-deploy"),
    ("ecommerce", "ecommerce-payment-deploy"),
    ("ecommerce", "ecommerce-product-deploy"),
    ("ecommerce", "ecommerce-search-deploy"),
    ("ecommerce", "ecommerce-user-deploy"),
]


def emit(result, detail=""):
    if not VM_URL:
        return
    now = int(time.time())
    now_ms = now * 1000
    labels = f'cluster="{CLUSTER}",result="{result}"'
    lines = [
        f"pg_main_ca_autosync_total{{{labels}}} 1 {now_ms}",
        f"pg_main_ca_autosync_last_event_timestamp_seconds{{{labels}}} {now} {now_ms}",
    ]
    if detail:
        print(f"[autosync] {result}: {detail}", flush=True)
    probe.vm_push(lines)


def drift_rounds():
    """过去 48h 内漂移 > 0 的连续轮数（按 1h 步长采样，23h 周期下两轮跨度 >= 20h）。"""
    end = int(time.time())
    start = end - 48 * 3600
    url = VM_URL + "/api/v1/query_range?" + urllib.parse.urlencode({
        "query": f'pg_main_ca_drift_count{{cluster="{CLUSTER}"}} > 0',
        "start": start, "end": end, "step": "1h",
    })
    with urllib.request.urlopen(url, timeout=20) as resp:
        result = json.load(resp).get("data", {}).get("result") or []
        values = result[0].get("values", []) if result else []
    if len(values) < 2:
        return 0, 0
    span = float(values[-1][0]) - float(values[0][0])
    return len(values), span


def replace_first_cert(text, new_pem, expected_fp):
    """只判断并替换第一个证书块；后续块（如 redis 的 my-global-root-ca）一律原样保留。

    2026-12-23 演练教训：旧版写成「替换第一个指纹 != expected_fp 的块」，
    当 PG CA 已正确时会继续命中并覆盖 redis CA，导致 config-center Redis TLS 失败。
    """
    lines = text.splitlines(keepends=True)
    out = []
    i = 0
    first_seen = False
    changed = False
    while i < len(lines):
        m = re.match(r"^([ \t]*)-----BEGIN CERTIFICATE-----\s*$", lines[i])
        if not m:
            out.append(lines[i])
            i += 1
            continue
        indent = m.group(1)
        j = i + 1
        while j < len(lines) and "-----END CERTIFICATE-----" not in lines[j]:
            j += 1
        if j >= len(lines):
            out.append(lines[i])
            i += 1
            continue
        if not first_seen:
            first_seen = True
            bare = probe.normalize_pem("".join(lines[i:j + 1]))
            if probe.pem_sha256(bare) != expected_fp:
                out.append("".join(indent + line + "\n" for line in new_pem.splitlines()))
                changed = True
                i = j + 1
                continue
        out.extend(lines[i:j + 1])
        i = j + 1
    return "".join(out), changed


def replace_cc_ca(text, new_pem):
    """精确替换 Config Center bootstrap.yaml 中 data.database.postgres.tls.ca_pem 块。

    锚定 ssl_mode: verify-full 之后的第一个 ca_pem，避免误碰 redis 的 ca_pem。
    """
    anchor = text.find("ssl_mode: verify-full")
    if anchor < 0:
        return text, False
    pat = re.compile(
        r"(?m)^([ \t]+ca_pem:\s*\|[-+]?\s*\n)"
        r"((?:[ \t]+.*\n)*?[ \t]*-----END CERTIFICATE-----\s*\n)"
    )
    m = pat.search(text, anchor)
    if not m:
        return text, False
    indent = "          "  # 与 mapping.yaml 产出的 10 空格缩进一致
    indented = "".join(indent + line + "\n" for line in new_pem.splitlines())
    return text[:m.start()] + m.group(1) + indented + text[m.end():], True


def patch_secret(ns, name, key, value):
    b64 = base64.b64encode(value.encode("utf-8")).decode("ascii")
    probe.kube_patch(f"/api/v1/namespaces/{ns}/secrets/{name}", {"data": {key: b64}})


def rollout_all():
    stamp = str(time.time_ns())
    for ns, name in DEPLOYMENTS:
        probe.kube_patch(
            f"/apis/apps/v1/namespaces/{ns}/deployments/{name}",
            {"spec": {"template": {"metadata": {"annotations": {"pg-ca-sync/autosync-at": stamp}}}}},
        )


def wait_ready():
    deadline = time.time() + ROLLOUT_TIMEOUT
    while time.time() < deadline:
        pending = []
        for ns, name in DEPLOYMENTS:
            d = probe.kube_get(f"/apis/apps/v1/namespaces/{ns}/deployments/{name}")
            spec = d["spec"]
            status = d.get("status") or {}
            want = spec.get("replicas", 1)
            if (status.get("readyReplicas", 0) < want
                    or status.get("updatedReplicas", 0) < want):
                pending.append(f"{ns}/{name}")
        if not pending:
            return True
        print(f"[autosync] waiting: {', '.join(pending)}", flush=True)
        time.sleep(10)
    return False


def cc_put_value(service, value, comment):
    body = {
        "namespace": service, "environment": probe.CC_ENV, "key": probe.CC_KEY,
        "format": "CONFIG_FORMAT_YAML", "value": value, "is_secret": False,
        "comment": comment,
        "description": "由 pg-ca-watch autosync 按权威 CA 同步",
    }
    probe.cc_rpc("PutKey", body)


def main():
    if not VM_URL:
        raise SystemExit("VM_URL not set")
    cluster = probe.kube_get(f"/apis/postgresql.cnpg.io/v1/namespaces/{NS}/clusters/{CLUSTER}")
    phase = (cluster.get("status") or {}).get("phase", "")
    expiry = cluster["status"]["certificates"]["expirations"]["pg-main-ca"]
    remaining_days = (probe.parse_cnpg_expiry(expiry) - time.time()) / 86400
    new_pem = probe.normalize_pem(probe.secret_value(NS, "pg-main-ca", "ca.crt"))
    expected_fp = probe.pem_sha256(new_pem)

    drift = probe.scan(expected_fp)
    rounds, span = drift_rounds()
    print(json.dumps({
        "phase": phase, "remaining_days": round(remaining_days, 1),
        "drift_count": len(drift), "drift_rounds": rounds, "span_hours": round(span / 3600, 1),
    }, ensure_ascii=False), flush=True)

    if not drift:
        emit("skip", "no drift")
        return
    if rounds < 2 or span < 20 * 3600:
        emit("skip", f"drift not sustained: rounds={rounds}, span={span / 3600:.1f}h")
        return
    if remaining_days <= MIN_REMAINING_DAYS:
        emit("gate-blocked", f"new CA remaining {remaining_days:.1f}d <= {MIN_REMAINING_DAYS}d")
        return
    if phase != "Cluster in healthy state":
        emit("gate-blocked", f"CNPG phase={phase}")
        return

    secret_backup = []
    cc_backup = []
    try:
        for ns, name, key in probe.PINNED_SECRETS:
            old = probe.secret_value(ns, name, key)
            new_text, ok = replace_first_cert(old, new_pem, expected_fp)
            if ok:
                secret_backup.append((ns, name, key, old))
                patch_secret(ns, name, key, new_text)
                print(f"[autosync] patched secret {ns}/{name}:{key}", flush=True)

        comment = f"pg-ca-watch autosync {time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())}"
        for svc in probe.CC_SERVICES:
            old = probe.cc_get_value(svc)
            new_text, ok = replace_cc_ca(old, new_pem)
            if ok and new_text != old:
                cc_backup.append((svc, old))
                cc_put_value(svc, new_text, comment)
                print(f"[autosync] PutKey {probe.CC_ENV}/{svc}/{probe.CC_KEY}", flush=True)

        rollout_all()
        if not wait_ready():
            raise RuntimeError("rollout timed out")
        if probe.scan(expected_fp):
            raise RuntimeError("drift still present after sync")
        emit("success", f"synced {len(secret_backup)} secrets, {len(cc_backup)} CC keys")
    except Exception as e:
        print(f"[autosync] FAILED: {e}; rolling back", flush=True)
        for ns, name, key, old in reversed(secret_backup):
            try:
                patch_secret(ns, name, key, old)
            except Exception as rb_e:
                print(f"[autosync] rollback secret failed {ns}/{name}: {rb_e}", flush=True)
        for svc, old in reversed(cc_backup):
            try:
                cc_put_value(svc, old, "pg-ca-watch autosync rollback")
            except Exception as rb_e:
                print(f"[autosync] rollback CC failed {svc}: {rb_e}", flush=True)
        if secret_backup or cc_backup:
            rollout_all()
            wait_ready()
        emit("rollback", str(e))
        raise


if __name__ == "__main__":
    main()
