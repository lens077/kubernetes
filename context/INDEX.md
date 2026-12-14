# context/ — 知识库索引

AI 按 **团队 → 框架 → 决策 → 项目/模块** 的路径逐层缩小范围，不需要遍历全仓。
每一层都有 `INDEX.md` 作为入口。本仓是**集群安装器 + 组件库 + 边缘运维**仓，不是业务服务仓：
`project/kubernetes/` 下按基础设施模块分目录，而非按微服务分。

```
context/
├── team/                          团队级 —— 所有会话必须遵循的集群操作契约
├── harness-framework/             AI 协作机制本身（知识分层 / E3 / 纠错沉淀）
├── decisions/                     决策记录 —— 路径即状态（implemented/proposed/rejected）
└── project/kubernetes/            集群模块级 —— 一模块一目录，experience/ 一坑一文件
```

## 四层分别是什么、何时进哪层

> 逐篇清单只维护在各层自己的 `INDEX.md` 里；本文件是路由，不列第二份清单。

| 层 | 入口 | 什么时候进来 | 这一层的 INDEX 额外回答什么 |
|---|---|---|---|
| 团队级 | [team/INDEX.md](team/INDEX.md) | 动集群前查约束：拓扑 / 凭据 / 升级顺序 / 不可逆动作 / 版本线 / 验收 | 每条约束**违反后会怎样** |
| 框架工程级 | [harness-framework/INDEX.md](harness-framework/INDEX.md) | 改 AI 协作机制本身：知识分层、E3、纠错沉淀 | 每份文档**约束什么** |
| 决策记录 | [decisions/INDEX.md](decisions/INDEX.md) | 改硬规则 / 真相源归属 / 门禁职责之前 | 现行决策、**打败了谁**、付出了什么 |
| 项目级 | [project/INDEX.md](project/INDEX.md) | 项目入口，逐模块清单在各模块 INDEX | 查某个基础设施模块的架构与踩坑 | 按模块分目录，`experience/` 一坑一文件 |

**最常用的两个入口**：

- [team/runbook.md](team/runbook.md) —— 可执行入口，§0.1 是按改动类型的必读路由。
- [team/topology.md](team/topology.md) —— 集群拓扑与操作位置的唯一事实表。

## 事实表与真相源

| 事实 | 真相源 | 不是真相源 |
|---|---|---|
| 节点 / siteId / 边缘入口 | [team/topology.md](team/topology.md) + `hosts/` | 聊天里的记忆、`node1` 上的旧脚本 |
| 组件开关与契约 | `bootstrap/config.env` + `components/<x>/component.env` | 历史 TODO 段 |
| 版本线与升级顺序 | [team/upgrade-order.md](team/upgrade-order.md) | 各组件 README 的零散版本号 |
| 进度 | `TODO.md`（唯一） | `tasks/*.md` 的计划状态、当日日志 |
| 凭据 | OpenBao + ESO | 仓库文件、聊天记录 |

判据：**每次都要现搜的结构性事实** → 进 `context/team/`；**需要解释「为什么」的经验** → 进 `context/project/kubernetes/<模块>/experience/`。

## 与 `~/.workbuddy/memory` 的关系

`context/` 是**唯一可 diff、可 review、可 rollback 的真相源**。
`.workbuddy/memory/MEMORY.md` 只保留判障速查与项目长期常识的精简版，避免两处口径漂移；
两者冲突时以 `context/` 为准，并把差异修回 memory。

## 检索约定

- **不要全仓 grep 找规范**。先看本文件 → 进对应层 `INDEX.md` → 再进具体文件。
- 找不到对应知识 ≠ 没有约束。先读 `TODO.md` 与根目录 `*-RUNBOOK.md`，读完把结论沉淀回来。
- **INDEX 行只写「管什么、何时读」，不写结论**：根 INDEX 单元格 ≤ 120 字、各层 ≤ 200 字（`[INDEX-LINE]`）。
- 本目录自身的结构由门禁守着：链接可达、INDEX 覆盖（不许孤儿）、frontmatter、经验格式、
  `AGENTS.md` 预算、`affects:` 路径存在性。改完跑 `bash scripts/verify-context.sh`，
  CI 两侧都接了 `context-gate`。存量豁免见 `baselines/`（反向棘轮）。
