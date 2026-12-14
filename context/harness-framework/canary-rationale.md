---
name: canary-rationale
layer: harness-framework
description: canary 门禁元评测的原因与判据
---

# canary：门禁的门禁

判据只有一个：**它红过吗**。脚本在、CI 在，断言可能恒绿。

ecommerce 的教训：钩子九个月静默失效、探针恒绿十七天。本仓 adopting 时
`harness-kit/bin/harness` 在 git 里存在但工作区被宿主 safe-delete 移除——
照抄目录结构会得到一个跑不起来的门禁。因此 canary 必须实跑通过才算接入完成。

做法：临时沙箱 → 干净模板必须绿 → 每个 tag 注错必须红且 tag 正确 → 元断言 tag ↔ 探针双向覆盖。

