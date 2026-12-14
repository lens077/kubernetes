# context/team/ — 团队级规范

**范围**：所有会话、所有模块都必须遵循。判据：**换个组件、换个节点，它依然成立**。

| 文件 | 约束什么 | 违反的后果 |
|---|---|---|
| [runbook.md](runbook.md) | 提交前必跑的命令与验收锚点、按改动类型的必读路由 | 靠模型自报放行、跳过集群验收 |
| [topology.md](topology.md) | 节点 / siteId / 边缘入口 / 操作位置的唯一事实表 | 把 node1 旧脚本的结论当现网、把 target 的 localhost 当边缘主机 |
| [credentials.md](credentials.md) | OpenBao 真相源、ESO 物化、本地凭据文件边界 | 凭据入库、轮换漏掉消费方 |
| [upgrade-order.md](upgrade-order.md) | 客户端先于服务端、版本线、schema 迁移快照 | `Newt ping outdated config version`、隧道断连误判为故障 |
| [irreversible-actions.md](irreversible-actions.md) | 不可逆动作的授权边界与执行纪律 | 重复确认拖慢工作、或越权 apply 到生产 |
| [live-facts.md](live-facts.md) | 目标 / 实现 / 观测归属；运行态现查而非文档快照 | 把一次探测写成稳态基线 |
| [component-contract.md](component-contract.md) | 一目录一组件：`component.env`/`install.sh`/`values.yaml`/`README` 契约 | 重装时组件漂移、开关失效 |
| [shell-scripting.md](shell-scripting.md) | macOS Bash 3.2 兼容与 `set -u` 空数组边界 | 脚本在入口第一条命令前退出 |
| [observability.md](observability.md) | 指标 / 日志 / 告警的归属与门禁判据 | 探针恒绿、把缺失当零值 |
| [safety.md](safety.md) | 主机级定时任务、备份顺序、退役流程 | 直接删 WATCH 行导致事件永久滞留 |

## 不属于这一层的

- 某个集群模块特有的坑 → `context/project/kubernetes/<模块>/experience/`
- AI 协作机制本身 → `context/harness-framework/`
- 架构决策与替代方案 → `context/decisions/`
