#!/usr/bin/env python3
"""CrowdSec 客户端 nft 落地 ↔ 中央 LAPI 对账（默认只读，--auto-fix 才自愈）。

2026-12-23 事故：k1、k2、k3、node1、node2、node3 六台主机的 `table ip crowdsec` 里残留了
已过期决策的 nft 元素（含边缘 IP 106.55.46.23），包在 netfilter 被 drop，表现为
「tcpdump 能看到 SYN-ACK 但连接不成立」，4 个 newt 站点离线。当时只能逐台手工
`nft delete element` 修复（见
context/project/kubernetes/edge/experience/crowdsec-stale-nft-ban-blocks-edge.md）。

本脚本把这个判据做成可定时跑的东西：systemd timer 每 3h 跑一次，结论推成 OTLP
指标交给 Gatus 查 VictoriaMetrics；命中边缘 IP 时在「LAPI 里并没有这条 ban」的前提下
自动删除元素（自愈），否则只告警（因为删了 bouncer 会在 10s 内重新加回来）。

输出的指标（OTLP gauge，resource 带 host.name → VM 里是 host_name 标签）：
  crowdsec_reconcile_ok                      1=通过 0=有问题（含 LAPI 不可达等）
  crowdsec_reconcile_stale_elements          nft 有、LAPI 活跃 ban 里没有的残留元素数
  crowdsec_reconcile_blocked_edge_elements   nft 里命中 EDGE_IP 的元素数（须 0）
  crowdsec_reconcile_edge_ip_in_lapi         中央 LAPI 是否判了 EDGE_IP（须 0）
  crowdsec_reconcile_lapi_reachable          能否取到 /v1/decisions/stream（0/1）
  crowdsec_reconcile_edge_allow_present      边缘 IP 白名单规则在位（0/1，bouncer set-only 模式的硬保护）
  crowdsec_reconcile_run_timestamp_seconds   心跳（死人开关；Gatus 查 8h 内有 6 台上报）
  crowdsec_reconcile_autofix_elements        本次运行自动删除的元素数（单次值，不是计数器）

踩过的坑（别改回去）：
  * 只查 `iptables -L` / `cscli decisions list` 会得到「没有封禁」的错结论：bouncer 用独立
    nft 表（`table ip crowdsec`），而且元素会在决策过期后继续留在 set 里直到自己的 timeout。
  * LAPI 拉取失败时**不能**把 nft 全量算成 stale（会假红）；单独报 lapi_reachable=0。
  * stale 判定有极小时间窗（LAPI 刚删决策、bouncer 还没在 10s 周期里删元素）：发现候选
    后隔 SLEEP_BETWEEN 秒复采一遍，仍在才算残留。
  * stream 载荷约 2.1MB（1.46 万条 ban），平时 1s 返回、偶发 >45s；必须 gzip + 重试，
    一次超时就判「LAPI 挂了」会假红（实测踩过）。
  * 本脚本只 GET stream，不改 LAPI 状态、不重启任何服务。
"""
import argparse
import gzip
import ipaddress
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

DEFAULTS = {
    "HOST_LABEL": (os.uname().nodename or "unknown").split(".")[0],
    "EDGE_IP": "106.55.46.23",
    "OTLP_ENDPOINT": "https://otlp-dev.apikv.com/v1/metrics",
    "TOKEN_FILE": "/etc/crowdsec-reconcile/otlp.token",
    "BOUNCER_CONF": "/etc/crowdsec/bouncers/crowdsec-firewall-bouncer.yaml",
    "NFT_RULES_FILE": "/etc/crowdsec-reconcile/crowdsec-nft-rules.nft",
    "SLEEP_BETWEEN": "12",       # > bouncer update_frequency(10s)，stale 复查用
    "LAPI_TIMEOUT": "45",
    "LAPI_ATTEMPTS": "3",
}

METRIC_NAMES = {
    "ok": "crowdsec_reconcile_ok",
    "stale": "crowdsec_reconcile_stale_elements",
    "blocked": "crowdsec_reconcile_blocked_edge_elements",
    "edge_in_lapi": "crowdsec_reconcile_edge_ip_in_lapi",
    "lapi_ok": "crowdsec_reconcile_lapi_reachable",
    "allow": "crowdsec_reconcile_edge_allow_present",
    "autofix": "crowdsec_reconcile_autofix_elements",
    "run_ts": "crowdsec_reconcile_run_timestamp_seconds",
}


def log(msg):
    print(f"crowdsec-nft-reconcile: {msg}", flush=True)


def load_config(path):
    cfg = dict(DEFAULTS)
    if path and os.path.isfile(path):
        with open(path, encoding="utf-8") as fh:
            for line in fh:
                s = line.strip()
                if not s or s.startswith("#") or "=" not in s:
                    continue
                k, v = s.split("=", 1)
                cfg[k.strip()] = v.strip().strip('"').strip("'")
    return cfg


def parse_yaml_subset(text):
    """bouncer 配置只需要「缩进映射 + 标量」这一子集，避免引 pyyaml 依赖。"""
    root = {}
    stack = [(-1, root)]
    for raw in text.splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        m = re.match(r"^(\s*)([A-Za-z0-9_.-]+):\s*(.*)$", raw)
        if not m:
            continue
        indent, key, val = len(m.group(1)), m.group(2), m.group(3).strip()
        while stack and indent <= stack[-1][0]:
            stack.pop()
        parent = stack[-1][1]
        if val == "":
            node = {}
            parent[key] = node
            stack.append((indent, node))
        else:
            parent[key] = val.strip("'\"")
    return root


def parse_bouncer(path):
    """返回 dict(api_url, api_key, tables={'ip':..., 'ip6':...})；缺文件返回 None。"""
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8") as fh:
        doc = parse_yaml_subset(fh.read())
    nft = doc.get("nftables") or {}
    return {
        "api_url": doc.get("api_url") or "",
        "api_key": doc.get("api_key") or "",
        "tables": {
            "ip": ((nft.get("ipv4") or {}).get("table") or "crowdsec"),
            "ip6": ((nft.get("ipv6") or {}).get("table") or "crowdsec6"),
        },
    }


def norm_ip(value):
    try:
        return ipaddress.ip_address(str(value)).compressed
    except ValueError:
        return None


def nft_list_sets(family, table):
    """返回 {set_name: [原始 val, ...]}；表不存在或 nft 报错返回 None。"""
    try:
        proc = subprocess.run(
            ["nft", "-j", "list", "table", family, table],
            capture_output=True, text=True, timeout=30,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired) as exc:
        log(f"nft list {family} {table} 失败: {exc}")
        return None
    if proc.returncode != 0:
        return None
    try:
        data = json.loads(proc.stdout or "{}")
    except json.JSONDecodeError:
        return None
    out = {}
    for item in data.get("nftables", []):
        s = item.get("set")
        if not isinstance(s, dict):
            continue
        vals = []
        for e in s.get("elem", []) or []:
            v = e
            if isinstance(v, dict) and "elem" in v:
                v = v["elem"]
            if isinstance(v, dict) and "val" in v:
                v = v["val"]
            if isinstance(v, dict):          # interval / prefix 形态
                p = v.get("prefix") or v.get("range") or {}
                v = (p.get("addr") or p.get("start") or "") if isinstance(p, dict) else ""
            v = str(v)
            if v:
                vals.append(v)
        out[s.get("name", "?")] = vals
    return out


def collect_nft(tables):
    """→ (sets_by_family, table_present)"""
    result, present = {}, False
    for family in ("ip", "ip6"):
        sets = nft_list_sets(family, tables.get(family, "crowdsec"))
        if sets is not None:
            present = True
            result[family] = sets
    return result, present


def collect_items(tables):
    """→ ([(family, set_name, raw)], set(归一化值), table_present)"""
    sets, present = collect_nft(tables)
    items, normalized = [], set()
    for family, s in sets.items():
        for name, vals in s.items():
            for raw in vals:
                items.append((family, name, raw))
                normalized.add(norm_ip(raw) or raw)
    return items, normalized, present


def fetch_lapi_bans(api_url, api_key, timeout, attempts):
    """GET /v1/decisions/stream?startup=true → (set of normalized ban values, total)"""
    url = api_url.rstrip("/") + "/v1/decisions/stream?startup=true"
    last = None
    for i in range(attempts):
        try:
            req = urllib.request.Request(
                url, headers={"X-Api-Key": api_key, "Accept-Encoding": "gzip"})
            with urllib.request.urlopen(req, timeout=timeout) as resp:
                raw = resp.read()
                if resp.headers.get("Content-Encoding") == "gzip":
                    raw = gzip.decompress(raw)
                payload = json.loads(raw)
            bans, total = set(), 0
            for d in payload.get("new") or []:
                if (d.get("type") or "") != "ban":
                    continue
                total += 1
                bans.add(norm_ip(d.get("value")) or str(d.get("value") or ""))
            return bans, total
        except (urllib.error.URLError, urllib.error.HTTPError, OSError, ValueError) as exc:
            last = exc
            if i + 1 < attempts:
                log(f"LAPI stream 第 {i + 1} 次失败（{exc}），{2 ** i}s 后重试")
                time.sleep(2 ** i)
    raise last


def bouncer_active():
    try:
        proc = subprocess.run(
            ["systemctl", "is-active", "crowdsec-firewall-bouncer"],
            capture_output=True, text=True, timeout=10,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired):
        return None
    return proc.returncode == 0


def push_otlp(endpoint, token, host_label, metrics):
    now = str(time.time_ns())
    mlist = [{
        "name": METRIC_NAMES[k],
        "gauge": {"dataPoints": [{"asDouble": float(v), "timeUnixNano": now}]},
    } for k, v in metrics.items()]
    body = json.dumps({
        "resourceMetrics": [{
            "resource": {"attributes": [
                {"key": "host.name", "value": {"stringValue": host_label}},
                {"key": "service.name", "value": {"stringValue": "crowdsec-reconcile"}},
            ]},
            "scopeMetrics": [{"metrics": mlist}],
        }]
    }).encode()
    req = urllib.request.Request(
        endpoint, data=body,
        headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=20) as resp:
        resp.read()


def nft_delete(elements, tables):
    """elements: [(family, set_name, raw)] → (ok, stderr)"""
    if not elements:
        return True, ""
    script = "".join(
        f"delete element {family} {tables.get(family, 'crowdsec')} {name} {{ {raw} }}\n"
        for family, name, raw in elements)
    try:
        proc = subprocess.run(["nft", "-f", "-"], input=script, text=True,
                              capture_output=True, timeout=120)
    except (FileNotFoundError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)
    return proc.returncode == 0, (proc.stderr or "").strip()[:400]


ALLOW_CHAINS = (("ip", "crowdsec", "crowdsec-chain-input"),
                ("ip", "crowdsec", "crowdsec-chain-forward"))


def nft_chain_has_edge_allow(family, table, chain, edge):
    """链里是否已有 `ip saddr <edge> ... accept` 规则（且排在 drop 之前）。"""
    try:
        proc = subprocess.run(["nft", "-j", "list", "chain", family, table, chain],
                              capture_output=True, text=True, timeout=20)
        if proc.returncode != 0:
            return False
        data = json.loads(proc.stdout or "{}")
    except (FileNotFoundError, subprocess.TimeoutExpired, json.JSONDecodeError, OSError):
        return False
    for item in data.get("nftables", []):
        rule = item.get("rule")
        if not isinstance(rule, dict) or rule.get("chain") != chain:
            continue
        expr = rule.get("expr") or []
        hit_edge = any(
            isinstance(e.get("match"), dict)
            and (e["match"].get("right") == edge)
            and isinstance(e["match"].get("left"), dict)
            and isinstance(e["match"]["left"].get("payload"), dict)
            and e["match"]["left"]["payload"].get("field") == "saddr"
            for e in expr
        )
        if hit_edge and any("accept" in e for e in expr):
            return True
    return False


def edge_allow_present(edge):
    return int(all(nft_chain_has_edge_allow(f, t, c, edge) for f, t, c in ALLOW_CHAINS))


def ensure_edge_allow(cfg, edge):
    """白名单规则缺失时重建托管 nft 规则（不清空 set 内容）。"""
    if edge_allow_present(edge):
        return
    rules_file = cfg.get("NFT_RULES_FILE", DEFAULTS["NFT_RULES_FILE"])
    try:
        proc = subprocess.run(["nft", "-f", rules_file], capture_output=True,
                              text=True, timeout=30)
        if proc.returncode != 0:
            log(f"重建边缘 IP 白名单规则失败: {(proc.stderr or '').strip()[:300]}")
        else:
            log("检测到边缘 IP 白名单缺失，已重建托管 nft 规则")
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError) as exc:
        log(f"重建边缘 IP 白名单规则失败: {exc}")


def reconcile(cfg, bouncer, edge, problems):
    """采一次 nft + LAPI，返回 result dict（不改任何状态）。"""
    res = {"ok": 0, "stale": 0, "blocked": 0, "edge_in_lapi": 0,
           "lapi_ok": 0, "allow": 0, "lapi_bans": 0,
           "sets": {}, "items": [], "lapi_set": None}
    tables = bouncer["tables"]

    lapi_set = None
    if bouncer["api_url"] and bouncer["api_key"]:
        try:
            lapi_set, res["lapi_bans"] = fetch_lapi_bans(
                bouncer["api_url"], bouncer["api_key"],
                float(cfg["LAPI_TIMEOUT"]), int(cfg["LAPI_ATTEMPTS"]))
            res["lapi_ok"] = 1
        except (urllib.error.URLError, urllib.error.HTTPError, OSError, ValueError) as exc:
            problems.append(f"LAPI stream 失败: {exc}")
    else:
        problems.append("bouncer 配置里缺 api_url/api_key")
    res["lapi_set"] = lapi_set

    items, normalized, present = collect_items(tables)
    res["items"] = items
    res["sets"] = {f: {n: len(v) for n, v in s.items()} for f, s in collect_nft(tables)[0].items()}
    res["blocked"] = sum(1 for _, _, raw in items if (norm_ip(raw) or raw) == edge)
    if not present:
        problems.append("nft 里找不到 crowdsec 表（bouncer 没起？）")

    if lapi_set is not None:
        res["edge_in_lapi"] = 1 if edge in lapi_set else 0
        stale = normalized - lapi_set
        if stale:
            # 复查：等一个 bouncer 同步周期，再采 nft + LAPI，仍在才算真残留
            time.sleep(float(cfg["SLEEP_BETWEEN"]))
            items2, normalized2, present2 = collect_items(tables)
            try:
                lapi_set2, res["lapi_bans"] = fetch_lapi_bans(
                    bouncer["api_url"], bouncer["api_key"],
                    float(cfg["LAPI_TIMEOUT"]), int(cfg["LAPI_ATTEMPTS"]))
                stale = normalized2 - lapi_set2
                res["lapi_set"] = lapi_set2
                res["edge_in_lapi"] = 1 if edge in lapi_set2 else 0
            except (urllib.error.URLError, urllib.error.HTTPError, OSError, ValueError) as exc:
                problems.append(f"LAPI 复查失败: {exc}")
                stale = set()
            res["items"] = items2
            res["blocked"] = sum(1 for _, _, raw in items2 if (norm_ip(raw) or raw) == edge)
            present = present2
        res["stale"] = len(stale)

    active = bouncer_active()
    if active is False:
        problems.append("crowdsec-firewall-bouncer 不是 active")
    res["allow"] = edge_allow_present(edge)
    if res["allow"] == 0:
        problems.append(f"边缘 IP 白名单规则缺失（{cfg.get('NFT_RULES_FILE', DEFAULTS['NFT_RULES_FILE'])}）")
    res["ok"] = int(res["lapi_ok"] == 1 and present and res["blocked"] == 0
                    and res["edge_in_lapi"] == 0 and res["stale"] == 0
                    and res["allow"] == 1 and active is not False)
    return res


def main(argv=None):
    ap = argparse.ArgumentParser(description="CrowdSec 客户端 nft 与中央 LAPI 对账")
    ap.add_argument("--config", default="/etc/crowdsec-reconcile/config")
    ap.add_argument("--no-push", action="store_true", help="只检测，不推 OTLP（调试用）")
    ap.add_argument("--auto-fix", action="store_true",
                    help="命中 EDGE_IP 且 LAPI 里没有这条 ban 时自动删除元素（有闸门，见下）")
    ap.add_argument("--fix", action="store_true",
                    help="无条件删除命中 EDGE_IP 的元素（人工应急处置用）")
    ap.add_argument("--fix-stale", action="store_true",
                    help="同时删除全部不在 LAPI 活跃 ban 里的残留元素（配合 --fix/--auto-fix）")
    ap.add_argument("--json", action="store_true", help="把结论打成一行 JSON")
    args = ap.parse_args(argv)

    cfg = load_config(args.config)
    host = cfg["HOST_LABEL"]
    edge = norm_ip(cfg["EDGE_IP"]) or cfg["EDGE_IP"]
    problems = []
    autofix = 0

    # 硬保护优先于对账：bouncer fail-static 会长期保留旧规则，边缘 IP 白名单
    # 必须永远在 drop 之前生效；缺失就立刻重建托管 nft 规则再开始检测。
    ensure_edge_allow(cfg, edge)

    bouncer = parse_bouncer(cfg["BOUNCER_CONF"])
    if bouncer is None:
        problems.append(f"找不到 {cfg['BOUNCER_CONF']}")
        res = {"ok": 0, "stale": 0, "blocked": 0, "edge_in_lapi": 0,
               "lapi_ok": 0, "allow": edge_allow_present(edge), "lapi_bans": 0,
               "sets": {}, "items": [], "lapi_set": None}
    else:
        res = reconcile(cfg, bouncer, edge, problems)

        want_fix = args.fix or (args.auto_fix and res["blocked"] > 0 and res["edge_in_lapi"] == 0)
        if want_fix:
            victims = [(f, s, raw) for f, s, raw in res["items"]
                       if (norm_ip(raw) or raw) == edge]
            if args.fix_stale and res["lapi_set"] is not None:
                victims += [(f, s, raw) for f, s, raw in res["items"]
                            if (norm_ip(raw) or raw) not in res["lapi_set"]
                            and (norm_ip(raw) or raw) != edge]
            ok, err = nft_delete(victims, bouncer["tables"])
            log(f"删 nft 元素 {len(victims)} 个 ok={ok} {err}")
            if ok:
                autofix = len(victims)
                # 删完立刻重采一次，推的是修复后的真实状态。
                # 2026-12-24 实测踩坑：① 这里原来写 `res["ok"] = 1`，会把「删完重采时 LAPI
                # 超时 → lapi_ok=0」压成 ok=1，指标与 problems 自相矛盾；ok 只能由
                # reconcile() 自己算。② problems 是外部传入的 list，两次采集往里追加，
                # 第一次的 LAPI 超时会留在最终结果里；重采前必须清掉，否则同一份输出同时
                # 出现 ok=1 与「LAPI stream 失败」。
                time.sleep(1)
                first_pass = list(problems)
                problems.clear()
                res = reconcile(cfg, bouncer, edge, problems)
                if res["ok"] == 0:
                    problems.extend(p for p in first_pass if p not in problems)
            else:
                problems.append(f"删元素失败: {err}")
        elif args.auto_fix and res["blocked"] > 0 and res["edge_in_lapi"] == 1:
            problems.append("边缘 IP 在中央 LAPI 里被 ban（有决策），不在本机删了又会被加回："
                            "需在 node7 `docker exec crowdsec cscli decisions delete --ip "
                            f"{edge}`")

    token = ""
    if not args.no_push:
        try:
            with open(cfg["TOKEN_FILE"], encoding="utf-8") as fh:
                token = fh.read().strip()
        except OSError as exc:
            problems.append(f"读不到 OTLP token: {exc}")
        if token:
            try:
                push_otlp(cfg["OTLP_ENDPOINT"], token, host, {
                    "ok": res["ok"], "stale": res["stale"], "blocked": res["blocked"],
                    "edge_in_lapi": res["edge_in_lapi"], "lapi_ok": res["lapi_ok"],
                    "allow": res["allow"], "autofix": autofix, "run_ts": time.time(),
                })
            except (urllib.error.URLError, urllib.error.HTTPError, OSError) as exc:
                problems.append(f"OTLP 推送失败: {exc}")
        else:
            problems.append("OTLP token 为空，跳过推送")

    out = {
        "host": host, "edge_ip": edge, "ok": res["ok"], "stale": res["stale"],
        "blocked": res["blocked"], "edge_in_lapi": res["edge_in_lapi"],
        "lapi_ok": res["lapi_ok"], "allow": res["allow"],
        "lapi_bans": res["lapi_bans"],
        "autofix": autofix, "sets": res["sets"], "problems": problems,
    }
    if args.json:
        print(json.dumps(out, ensure_ascii=False))
    else:
        log(f"{host} edge={edge} ok={out['ok']} stale={out['stale']} "
            f"blocked={out['blocked']} edge_in_lapi={out['edge_in_lapi']} "
            f"lapi_ok={out['lapi_ok']} allow={out['allow']} "
            f"lapi_bans={out['lapi_bans']} "
            f"autofix={autofix} sets={out['sets']}")
        for p in problems:
            log("问题: " + p)
    return 0 if out["ok"] == 1 else 1


if __name__ == "__main__":
    sys.exit(main())
