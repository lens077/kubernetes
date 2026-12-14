---
name: safety
layer: team
description: 主机级定时任务、备份顺序与退役流程
---

# 运维安全

## 定时任务（node3）

证书续期 `apikv-cert-renew.timer` 走 DNSPod DNS-01，不依赖 80/443；变了才分发，
`distribute` 会 `docker restart traefik`。`pangolin-strict-route.timer` 必须 `docker exec pangolin`。

## host 字段陷阱

`/var/lib/host-watchdog/incidents.json` 与 `/var/lib/apikv-cert/notifications.json` 的 `"host"`
必须等于 `HOST_LABEL`，否则 `notify.py` 抛 `ValueError` → service `status=2`。

## 退役顺序

改清单 → `install.sh`（默认 dry-run，`CONFIRM=yes` 才写）→ `retire-check.sh`（清旧事件）。
直接删 WATCH 行不会删旧事件，会永久滞留。

