# edge — 模块入口

Pangolin / newt / Traefik / CrowdSec / SafeLine 边缘栈与隧道判障

## 文档

| 文件 | 管什么 |
|---|---|
| [target-siteid-localhost.md](experience/target-siteid-localhost.md) | 502/403 先查 targets.siteId，别先动 WAF |
| [safeline-poolsize-failopen.md](experience/safeline-poolsize-failopen.md) | SafeLine PoolSize 100 压垮 detector 导致误 403 |
| [crowdsec-bouncer-delete-side-effect.md](experience/crowdsec-bouncer-delete-side-effect.md) | cscli bouncers delete 会连带删同名活跃实例 |
| [crowdsec-stale-nft-ban-blocks-edge.md](experience/crowdsec-stale-nft-ban-blocks-edge.md) | 抓包能看到 SYN-ACK 但连接不成立：查客户端 nft 里的 crowdsec 残留封禁 |
