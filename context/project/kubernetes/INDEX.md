# context/project/kubernetes/ — 集群模块级

按基础设施模块分目录，每个模块下的 `experience/` 放踩坑记录（一坑一文件）。
本仓是安装器 + 组件库 + 边缘运维仓，模块名取自目录结构而非微服务名。

| 模块 | 入口 | 管什么 |
|---|---|---|
| [bootstrap/](bootstrap/INDEX.md) | 裸机 → 可用集群的 11 阶段安装器 | 阶段划分、断点续跑、离线包、配置唯一入口 |
| [components/](components/INDEX.md) | 组件库的清单、依赖、网关暴露 | 一目录一组件契约、依赖拓扑、`_external` 边界 |
| [edge/](edge/INDEX.md) | Pangolin / newt / Traefik / CrowdSec / SafeLine | 边缘栈、隧道端点、WAF fail-open、判障 |
| [observability/](observability/INDEX.md) | 指标 / 日志 / 告警 / 巡检 | vmalert 规则、OTel 改名、Gatus 探针 |
| [config-center/](config-center/INDEX.md) | 配置中心与 service token 轮换 | 声明优先、harvest 映射、operator 轮换三阶段 |
| [postgres/](postgres/INDEX.md) | CNPG 与 PostgreSQL | AppArmor signal 拦截、checkpoint 卡死 |
| [tooling/](tooling/INDEX.md) | 仓库工具与门禁 | harness 接线、verify 脚本、CI |

## 踩坑文档格式

`experience/<slug>.md` 用四段：症状 / 关键陷阱 / 处理 / 证据。
「证据」段每条带来源标签（`log`、`command`、`kubectl`、`code` 等），便于复跑。
模式性教训要写清触发它的具体事故，否则半年后会被凭直觉改回去。
