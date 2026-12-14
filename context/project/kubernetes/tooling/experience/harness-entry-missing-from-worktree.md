---
name: harness-entry-missing-from-worktree
layer: project/kubernetes/tooling
module: tooling
description: 照抄 harness-kit 目录会得到跑不起来的门禁
---

# 照抄 harness-kit 目录会得到跑不起来的门禁

## 症状

`harness/bin/harness check` 报「找不到文件」，CI 与 canary 全部失效。

## 关键陷阱

ecommerce 的 `harness-kit/` 工作区里没有 `bin/`，但 `harness.lock` 和 git 索引里有
`harness-kit/bin/harness`——宿主 safe-delete 拦截把文件从工作区移除，git 里仍在。
照 `cp -R harness-kit` 会复制出一个缺入口的 kit。

## 处理

从 git 恢复：`git show HEAD:harness-kit/bin/harness > harness/bin/harness` 并 chmod +x。
验收以 `harness/bin/harness canary` 通过为准，不以目录结构看起来完整为准。

## 证据

- [command] `git ls-files | grep bin/harness` 与 `ls harness-kit/bin` 对比。

