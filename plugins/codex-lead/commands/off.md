---
description: 在当前项目关闭 codex-lead 流程（已有的阶段、worktree 和记录都保留）
disable-model-invocation: true
allowed-tools: Bash(bash:*)
---

在当前项目目录用 Bash 工具运行：

```sh
bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/config.sh" set enabled off --project
```

把脚本输出告诉用户，再说明：关闭后在这个项目里说「让 codex 做」不会再走 codex-lead 流程；已有的阶段、worktree 和运行记录原样保留，`/codex-lead:on` 重新开启后可以用 `/codex-lead:resume` 接着做。还在运行的 Codex 不会被停止。

不要做其他事。
