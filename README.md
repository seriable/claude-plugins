# claude-plugins

[English](README.en.md) | 中文

Claude Code 插件市场。目前包含：

## codex-lead

Claude 当主控，Codex 写代码，双方互相审查的完整开发流程，适用于任何 git 项目。

- **全生命周期**：需求 → 设计 → 计划 → 实现 → 审查 → 合入 → 验收。需求由你确认，文档由 Codex 只读审查。
- **独立 worktree**：每个阶段一个分支和 worktree，Codex 在里面写代码（最多 3 个子代理并行），多个阶段可以同时推进。
- **双向审查**：每轮改动由全新的 Codex 会话只读审查，再加可设数量的 Claude 审查员并行审查；主控逐条核实后决定。谁写的代码就由另一方签核，主控不能签核自己的补丁。
- **争议交给你**：主控和审查方意见不一致时，每条争议有固定编号，原提出方回应一次，仍不一致就由你裁决。
- **安全合入**：审查对象固定为快照提交，审查后再改的部分必须补审；合入事务和全量测试都有全机锁，中断后可续做；补充说明有状态流转，漏交的要求会挡住合入。
- **断点续做**：状态文件只是索引，恢复时以 git、日志和进程状态为准，清空对话或换机器后都能接着做。

### 安装

在 Claude Code 里输入：

```
/plugin marketplace add seriable/claude-plugins
/plugin install codex-lead@seriable-plugins
```

然后：

1. 每台电脑一次：`/codex-lead:setup`（检查依赖；在 Codex 配置里开启子代理，先备份。不会改动全局沙箱设置）。
2. 每个项目一次：`/codex-lead:init`，核对生成的 `.claude/codex-lead/config.env`，填写 `project.md`。流程按项目开启、默认关闭：`init` 会顺带开启，之后用 `/codex-lead:on`、`/codex-lead:off` 切换；没开启的项目里说「让 codex 做」不会触发本流程。
3. 大功能用 `/codex-lead:plan <功能>`，小改动用 `/codex-lead:stage <名称> --quick`；也可以直接说「让 codex 做……」。

需要：git、[Codex CLI](https://github.com/openai/codex)（自行登录，需支持 `codex exec resume` 和 `-o`）、Python 3.7+；Windows 上需要 Git Bash。

默认会在仓库旁边建 `<仓库名>-wt` 目录放各阶段的 worktree（`/codex-lead:init --wt-root` 可改），并在 `~/.codex-lead/` 存放设置和锁。

### 命令

| 命令 | 作用 |
|---|---|
| `/codex-lead:plan <功能>` | 需求 → 设计 → 计划 |
| `/codex-lead:stage <阶段> [--quick]` | 开一个阶段：建 worktree、写任务说明、启动 Codex |
| `/codex-lead:status` | 各阶段进度 |
| `/codex-lead:usage [<功能或阶段>]` | Codex token 用量汇总 |
| `/codex-lead:on` / `/codex-lead:off` | 在当前项目开启 / 关闭本流程（默认关闭） |
| `/codex-lead:resume [<阶段>]` | 从断点继续 |
| `/codex-lead:accept <功能或阶段>` | 验收：逐条记录状态和证据 |
| `/codex-lead:config` | 查看设置 |
| `/codex-lead:config set <名称> <值> [--project]` | 修改设置（`--project` 只改当前项目） |
| `/codex-lead:config unset <名称> [--project]` | 恢复默认 |
| `/codex-lead:setup [--check]` | 本机 Codex 配置 |
| `/codex-lead:init` | 生成项目配置 |

### 设置

| 名称 | 含义 | 默认 |
|---|---|---|
| `enabled` | 这个项目是否使用本流程（on / off）；用 `/codex-lead:on`、`/codex-lead:off` 切换 | off |
| `reviewers` | 每轮除 Codex 外并行的 Claude 审查员数（0–8） | 1 |
| `review_lang` | 审查报告语言 | 简体中文 |
| `review_rounds` | 完整返修的轮数；之后只修阻断级问题和真实运行中出现的失败，构造出来的边角场景记为已知限制 | 2 |
| `review_format` | Codex 代码审查报告的格式：`json`（按固定结构输出，脚本渲染成 Markdown 并生成 triage 表格行）或 `markdown` | json |
| `codex_args` | 写代码的 Codex 运行额外带的参数，例如 `-m <模型> -c model_reasoning_effort=high` | 无 |
| `codex_review_args` | 审查（代码和文档）的 Codex 运行额外带的参数 | 无 |
| `codex_timeout` | 单次 Codex 运行的最长分钟数，超时结束整棵进程树并记为停工；0 = 不限 | 0 |

设置分层：默认值 → `~/.codex-lead/settings.env` → 项目 `.claude/codex-lead/config.env` → `local.env` → 环境变量。

### 注意

- Codex 以 `--dangerously-bypass-approvals-and-sandbox` 运行（Windows 沙箱会拦住测试），只在你信任的仓库里使用。审查的只读约束靠提示和前后对比检查，不是强制隔离。
- 插件不会替你调用任何付费 API；真实付费调用只由主控按你在 `project.md` 里批准的范围执行。

### 费用参考

作者实测：这种分工下 Claude Code 一侧比较省。非常重度使用的一天，Codex 大约花 300 美元，Claude Code 大约 100 美元。实际费用随项目规模、审查员数量和返修轮数变化，仅供参考。

详细说明见 [plugins/codex-lead/README.md](plugins/codex-lead/README.md)，设计见 [docs/design.md](docs/design.md)。

## 开发

```
bash tests/run.sh
```

测试使用假的 `codex`，不会调用真实服务。默认 4 个并行，`CL_TEST_JOBS=1` 改为串行；只跑某几个文件：`bash tests/run.sh test-merge.sh test-lock.sh`。

## 许可证

[MIT](LICENSE)
