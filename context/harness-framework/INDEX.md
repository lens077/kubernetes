# context/harness-framework/ — 框架工程级

**范围**：AI 协作机制**本身**的规则，不是集群约束。

| 文件 | 约束什么 |
|---|---|
| [knowledge-layering.md](knowledge-layering.md) | 一条知识进哪一层；`affects:` 反向索引与文档责任门禁 |
| [e3-execution.md](e3-execution.md) | 先估计 → 最小执行 → 失败才扩张；规模驱动开销 |
| [self-refinement.md](self-refinement.md) | 纠错 → 模式性判断 → 沉淀 → 复用 |
| [canary-rationale.md](canary-rationale.md) | 门禁元评测：判据是「它红过吗」，不是脚本存在 |

## 这一层为什么存在

没有这一层，`context/` 会在几十条知识后开始腐化：同一约束出现在两处逐渐分叉、
新知识不知道往哪放、一次性调试细节和长期约束混在一起。
