---
description: 为当前项目生成 codex-lead 配置（config.env、project.md），可选设置 worktree 根目录
argument-hint: '[--wt-root <纯英文目录>]'
disable-model-invocation: true
allowed-tools: Bash(bash:*), Bash(git:*), Read
---

在当前项目根目录用 Bash 工具运行：

```sh
bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/setup.sh" --init $ARGUMENTS
```

然后：
1. 读生成的 `.claude/codex-lead/config.env`，告诉用户识别到的安装、类型检查、格式检查、全量测试命令，请用户核对。
2. 项目路径含中文或空格、且用户没给 `--wt-root` 时，建议加一个纯英文的 worktree 根目录。
3. `project.md` 要和用户一起填（设计文档位置、测试前缀、给 Codex 的规则、主控规则），不要凭空编写。列出要填的项，问用户。
