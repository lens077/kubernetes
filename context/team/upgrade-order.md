---
name: upgrade-order
layer: team
description: 客户端先于服务端的升级顺序、版本线与迁移快照纪律
---

# 升级顺序与版本线

## 铁律

**升服务端前先升所有客户端**，否则报 `Newt ping outdated config version`。
服务端重启会断隧道几秒，客户端 502 自愈——**别手动重启客户端**。
判据是客户端日志 `Tunnel connection established` + `Server version` 匹配，不是 Pod Running。

Schema 迁移用 `sqlite3.backup()` 做一致性快照后再动。

## 版本线（易混）

| 组件 | 版本 |
|---|---|
| Pangolin（服务端，node7） | **1.28.3**（2026-12-12 升，schema 1.27.1→1.28.0→1.28.2 自动迁移） |
| newt（客户端，9 套） | **1.22.2**（2026-12-12 升；独立版本线，没有 1.28.3） |
| Gerbil | `fosrl/gerbil:latest` digest `88fd0f02`（⚠️ 以 node3 为准，Docker Hub 直拉会漂到 `9762e0d8`，WG 数据面失效） |
| Traefik | v3.8.0 |
| CrowdSec | node7 `v1.8.3` / node3 `v1.8.2`（:latest 补丁漂移，独立实例可接受） |
| Badger | v1.8.0（本地 vendor，零外部依赖，根治「拉不到 zip → 全 404」） |

版本随升级变化，变更时同时改本文件与 `TODO.md`，并在 `UPGRADE-RECORD-*.md` 留记录。
⚠️ **1.28.x 端口架构变更**：Dashboard API 3000 / Internal API 3001 / Web UI 3002 / AI gateway 3005；
traefik 后端须为 `pangolin:3002`(UI) + `pangolin:3000`(API)。
⚠️ **:latest 镜像（gerbil/crowdsec）迁移时必须从源机 `docker save` / `docker load` 对齐 digest**，不能信直拉。

## 证据

- 升级记录：`UPGRADE-RECORD-2026-11-25.md` 等。
- 服务器重启后的 502 自愈：`context/project/kubernetes/edge/experience/target-siteid-localhost.md`。

