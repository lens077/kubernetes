---
name: 2026-11-12-edge-migration-node3
layer: decisions
status: implemented
description: 边缘核心从 node1 迁到 node3：所有新塔、证书、定时任务与客户端配置以 node3 为准
---

# 决策：边缘核心迁到 node3

## 问题

node1 承载 pangolin/gerbil/traefik/crowdsec/SafeLine 与全部主机级定时任务，单点且资源受限；
需要把边缘核心迁到资源更充裕的 node3，同时保留可回退窗口。

## 决策

- node3 承接 pangolin + gerbil + traefik + crowdsec（无 newt 客户端）+ SafeLine 七容器 +
  casdoor/postgres/ntfy/webhook/redis-gorse/licensed + 静态站点。
- node1 退役：容器清零，80/443 空闲，只留 `crowdsec-firewall-bouncer`（指中心 LAPI）+ `fail2ban`。
- 定时任务、证书链、otelcol 全部迁 node3；node1 上对应 timer stop + disable。
- 站点 ID 重新分配，node1-local=1 等旧语义冻结在迁移文档中。

## 考虑过的替代方案

- **双活边缘** — 证书、target 与 LAPI 注册要双向同步，复杂度远超单节点收益。
- **保留 node1 只做证书机** — 证书续期已走 DNS-01，不依赖 80/443，单独留机无收益。

## 后果

- 排障时 node1 上的 `check_sites.py` 读冻结旧 db，结论过期；必须直读 node3。
- 迁移时 `host` 字段必须与 `HOST_LABEL` 一致，否则通知服务 `status=2`。
- 全记录见根目录 `EDGE-MIGRATION-2026-11-12.md`。

