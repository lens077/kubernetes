# postgres — 模块入口

CNPG 与 PostgreSQL 的 AppArmor signal 拦截

## 文档

| 文件 | 管什么 |
|---|---|
| [apparmor-signal-denied.md](experience/apparmor-signal-denied.md) | 容器化 PG checkpoint signal 被 AppArmor 拦截卡在 crash recovery |
| [cnpg-ca-rotation-stale-ca.md](experience/cnpg-ca-rotation-stale-ca.md) | CNPG 90 天 CA 轮换后硬编码旧 CA 导致 TLS 失败 |
