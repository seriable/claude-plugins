---
description: 汇总 Codex 的 token 用量（按阶段、按功能；写代码和审查分开）
argument-hint: '[功能名或阶段名]'
disable-model-invocation: true
allowed-tools: Bash(bash:*)
---

在当前项目目录用 Bash 工具运行：

```sh
bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/usage.sh" $ARGUMENTS
```

把结果整理成一张简短的表告诉用户（功能、阶段、写代码 token、审查 token、合计）。说明两点：这是 Codex 一侧的用量，不含 Claude Code 自己的；1.4.0 之前的运行没有记录 token，显示为 0。不要做其他事。
