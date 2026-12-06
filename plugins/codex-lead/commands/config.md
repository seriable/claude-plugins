---
description: 查看或修改 codex-lead 设置（每轮并行的 Claude 审查员数、审查语言、完整返修轮数）
argument-hint: '[set|unset] [reviewers|review_lang|review_rounds] [值] [--project]'
disable-model-invocation: true
allowed-tools: Bash(bash:*)
---

运行（用 Bash 工具，在当前项目目录）：

```sh
bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/config.sh" $ARGUMENTS
```

- 没有参数时显示当前生效的设置及来源。
- `set reviewers <0–8>`：每轮审查除 Codex 外并行开几个 Claude 审查员。`--project` 只改当前项目（写进 `.claude/codex-lead/config.env`，随仓库提交），否则改本机所有项目的默认值。
- `set review_lang <语言>`：审查报告语言。
- `set review_rounds <1–9>`：前几轮按完整门槛返修；之后只修阻断级问题和真实运行中出现的失败。
- `unset <名称>`：删除该层的设置。

把脚本输出原样告诉用户，再用一两句话说明改动会在下一轮审查生效。不要做其他事。
