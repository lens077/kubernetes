---
name: knowledge-layering
layer: harness-framework
description: 知识分层的落层判定与 frontmatter affects 反向索引
---

# 知识分层

| 知识类型 | 落层 |
|---|---|
| 换模块仍成立的操作约束 | `context/team/` |
| AI 协作机制本身 | `context/harness-framework/` |
| 决策与替代方案 | `context/decisions/` |
| 模块特有的坑 | `context/project/kubernetes/<模块>/experience/` |
| 结构性事实表 | 本仓为 `context/team/topology.md` + `hosts/` |

frontmatter 的 `affects:` 声明这份文档管辖哪些路径；这些路径被改动且文档标了
`doc-sync: required` 时，`DOC-SYNC` 门禁要求文档同批更新——这就是「改代码自动更新对应文档」的机械落点。

