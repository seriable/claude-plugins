---
description: 查看 codex-lead 各阶段的进度、待办和争议（只汇报，不改动）
disable-model-invocation: true
allowed-tools: Bash(bash:*), Bash(git:*), Bash(ls:*), Bash(tail:*), Bash(wc:*), Bash(ps:*), Bash(tasklist:*), Read
---

在当前项目目录，用 Bash 工具收集：

1. `bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/config.sh"`：当前设置和 worktree 根目录。
2. `bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/state.sh" list`：各阶段的索引（含旧布局的阶段）。
3. 对每个阶段做轻量核对（只读）：`git -C <worktree> status --short | wc -l`；是否已合入（state 的 phase 是 merged 或 accepted，且 `merged_commit` 是基线分支的祖先；不要用 `git branch --merged`，刚切出的空分支也会被它当成已合入）；`<runs>/<stage>/state.json` 里的补充说明状态、`disputes.sh list <stage>` 里 open 的争议；记录的包装进程 pid（`lock.sh _alive <pid>`）和阶段 Codex 进程锁的 `alive=`（锁名取自 `state.sh get <stage> runs` 的 `process_lock`；合入事务锁显示 `persistent=1`，不看 alive）。
4. `bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/lock.sh" status`：锁的持有情况。

给用户一张简短的表：阶段、分支、状态、补充说明（未交付 / 未确认）、open 争议、索引与核对是否一致、下一步。只汇报，不启动、不修改任何东西；不一致的地方建议用户运行 `/codex-lead:resume`。
