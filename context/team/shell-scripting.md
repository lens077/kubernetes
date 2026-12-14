---
name: shell-scripting
layer: team
description: macOS Bash 3.2 兼容与 set -u 空数组边界
---

# Shell 脚本边界

- 宿主脚本面向 macOS Bash 3.2，避免 bash 4+ 特性（关联数组、`${var^^}` 等）。
- `set -u` 下空数组展开会退出；用 `${arr[@]+"${arr[@]}"}` 或先判长度。
- hook 里继承的 `GIT_DIR` / `GIT_WORK_TREE` 会把工作树根解析错，探测前 `unset`。
- 凭据不写进脚本；通过环境变量或 `get_cred` 从真相源取。

