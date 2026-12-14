---
name: self-refinement
layer: harness-framework
description: 纠错沉淀闭环：模式性教训进 context，一次性 diff 不进
---

# 纠错沉淀

1. 记录纠错事实 → 2. 判断是模式性还是一次性 → 3. 模式性写进 `context/` → 4. 下次会话复用。

改动 harness 本身必须在改动处写清触发它的具体事故：规则能从代码读出来，理由不能。

典型模式性教训：`host` 字段陷阱、siteId localhost 语义、AppArmor signal 拦截、canary 恒绿。

