# 安装 codex-lead 插件

1. 在 Claude Code 里添加插件市场并安装（用户自己输入）：
   ```
   /plugin marketplace add seriable/claude-plugins
   /plugin install codex-lead@seriable-plugins
   ```
   装好后重启 Claude Code 或运行 `/reload-plugins`。
2. 每台电脑一次：`/codex-lead:setup`（写入 Codex 配置：开子代理，先备份；不改全局沙箱，插件运行 Codex 时自己带无沙箱参数）。
3. 每个项目一次：`/codex-lead:init [--wt-root <纯英文目录>]`，核对生成的 `config.env`，和主控一起填 `project.md`。流程按项目开启、默认关闭：`init` 会顺带开启，之后用 `/codex-lead:on`、`/codex-lead:off` 切换。
4. 设置：`/codex-lead:config` 查看；`/codex-lead:config set reviewers 2` 改每轮并行的 Claude 审查员数（`--project` 只改当前项目）。
5. 平时说「让 codex 做……」「你主控」，就会用 `codex-lead:workflow` 流程。大功能先 `/codex-lead:plan`，小改动 `/codex-lead:stage <名称> --quick`；`/codex-lead:status` 看进度，`/codex-lead:resume` 断点续做。

需要：git、Codex CLI（自行登录）、Python 3、Git Bash（Windows）；以及项目本身的工具链。

## 命令一览
| 命令 | 作用 |
|---|---|
| `/codex-lead:plan <功能>` | 需求 → 设计 → 计划，Codex 审文档，需求经你确认 |
| `/codex-lead:stage <阶段> [--quick]` | 开一个阶段（建 worktree、写说明、启动 Codex） |
| `/codex-lead:resume [<阶段>]` | 清空对话或中断后从断点继续 |
| `/codex-lead:accept <功能或阶段>` | 验收：逐条记录状态和证据，你来确认 |
| `/codex-lead:config` | 查看设置 |
| `/codex-lead:config set <名称> <值> [--project]` | 修改设置 |
| `/codex-lead:config unset <名称> [--project]` | 恢复默认 |
| `/codex-lead:setup [--check]` | 本机 Codex 配置 |
| `/codex-lead:init [--wt-root <目录>]` | 生成项目配置 |
| `/codex-lead:status` | 各阶段进度 |
| `/codex-lead:usage [<功能或阶段>]` | Codex token 用量汇总 |
| `/codex-lead:on` / `/codex-lead:off` | 在当前项目开启 / 关闭本流程（默认关闭） |

## 设置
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

Codex 写代码的子代理固定为最多 3 个。
