---
description: 检查本机依赖并写入 Codex 配置（开子代理；不改全局沙箱），每台电脑一次
argument-hint: '[--check]'
disable-model-invocation: true
allowed-tools: Bash(bash:*), Bash(git:*)
---

在当前项目目录用 Bash 工具运行：

- 参数含 `--check`：`bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/setup.sh"`，只检查。
- 否则：`bash "${CLAUDE_PLUGIN_ROOT}/skills/workflow/scripts/setup.sh" --apply`。这会修改 `~/.codex/config.toml`（先自动备份），运行前先告诉用户要改什么。

把检查结果简短告诉用户，`MISS` 的项目逐条说明怎么补。Codex 的登录和模型提供方由用户自己配置，不要碰账号和密钥。
