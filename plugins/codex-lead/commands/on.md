---
description: 在当前项目开启 codex-lead 流程（写进项目配置，随仓库提交）
disable-model-invocation: true
allowed-tools: Bash(bash:*)
---

在当前项目目录用 Bash 工具运行：

```sh
bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/config.sh" set enabled on --project
```

把脚本输出告诉用户，再说明两点：
- 这只对当前项目生效，写在 `.claude/codex-lead/config.env` 里；`/codex-lead:off` 关闭。
- 项目还没有运行过 `/codex-lead:init` 的话，建议接着运行它，核对识别到的测试命令并填写 `project.md`。

不要做其他事。
