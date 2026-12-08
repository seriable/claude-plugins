# codex-lead 更新记录

## 1.6.0

升级提示：项目没有开启（`enabled` 不是 on）时，`new-worktree.sh` 现在直接拒绝并以 78 退出；先运行 `/codex-lead:on`。Codex 代码审查默认改为结构化输出，模型提供方不支持时运行 `/codex-lead:config set review_format markdown`。

- 开关成为硬约束：未开启的项目起不了新阶段（已有阶段仍可查看和收尾）。环境变量 `CODEX_LEAD_ENABLED` 可临时覆盖。
- Codex 代码审查按固定结构输出（新设置 `review_format`，默认 json）：脚本保存 `cr<N>-codex.json`，渲染出同名 `.md`，意见数从数据里数。新脚本 `triage-rows.sh <stage> cr<N>` 直接生成 `triage.md` 表格的行。
- 新命令 `/codex-lead:usage`（`usage.sh`）：按功能和阶段汇总写代码、审查、文档审查的 Codex token 用量。
- 合入事务（`merge-verify.sh`、`merge-finish.sh`）迁到 `merge.py`，两个入口只加载配置。命令行、摘要、退出码、事务记录格式不变，旧版开始的事务可由新版续做。一次合入启动的进程明显减少。
- 阶段状态的事务改成 `scripts/ops/` 下有名字的文件（`state.sh _op <名称>`），不再执行调用方传入的代码；`state.py` 可被导入。
- 新测试：插件清单检查（版本一致、SKILL 章节齐全、文档里提到的脚本 / 模板 / 命令都存在、状态事务名字对得上），合入模块的单元测试。
- GitHub Actions 改为 push 和 pull request 都触发，语法检查覆盖全部 Python 文件。

## 1.5.0

升级提示：流程改为按项目开启，默认关闭。已经在用的项目要运行一次 `/codex-lead:on`（或在 `.claude/codex-lead/config.env` 里加 `CL_ENABLED='on'`）。

- 新设置 `enabled`（on / off，默认 off）：插件装在哪个范围都一样，只有开启了的项目才会走这套流程。未开启时主控只提示一句，不建 worktree、不启动 Codex。
- 新命令 `/codex-lead:on`、`/codex-lead:off`，写进项目的 `config.env`。`/codex-lead:init` 生成的配置默认开启。想对本机所有项目开启：`/codex-lead:config set enabled on`（不带 `--project`）。
- `config.sh get <名称>` 只输出一个设置的当前值。
- 修复 1.4.0 拆分 SKILL.md 时漏掉的「角色与原则」一节。

## 1.4.0

升级提示：争议和重跑批准不再从 `triage.md` 里识别。进行中的阶段如果有 open 争议，用 `disputes.sh open` 重新登记；首次失败、重跑通过的合入改用 `merge-finish.sh commit ... --approve-rerun "<证据和决定>"`。

- 争议改为脚本登记：新增 `disputes.sh open | respond | close | list`，状态存在阶段索引里，open 的争议阻止合入；`triage.md` 只写正文。
- 重跑批准改为提交时的参数 `--approve-rerun`，理由记入验证日志和阶段索引。摘要里 `rerun_approval` 的取值为 `none` 或 `required`。删除了审批串及其 Markdown 匹配规则。
- 新设置 `codex_args`、`codex_review_args`（给写代码 / 审查的 Codex 运行加参数，例如指定模型）和 `codex_timeout`（单次运行最长分钟数，超时结束整棵进程树并记为停工 `reason=timeout`）。沙箱参数可在配置文件里用 `CL_CODEX_SANDBOX`、`CL_CODEX_REVIEW_SANDBOX` 覆盖，默认不变。
- 运行和审查的摘要带 `tokens=`，阶段索引记录每次运行、每次审查的 token 数和审查累计 `review_tokens`。
- `lock.sh run` 支持 `--timeout <秒>`。
- `snapshot.sh --prune [<stage>]` 清理已合入阶段的快照引用。
- SKILL.md 精简到原来的一半左右：计划与验收、合入、恢复、通用经验移到 `skills/workflow/references/`，用到时再读。
- 提速：脚本互相调用时沿用父进程识别好的项目环境，不再每层重新识别；锁和状态的 Python 实现移到独立的 `lock.py`、`state.py`。
- 测试默认 4 个并行（`CL_TEST_JOBS`），可指定只跑某几个文件；加入 Windows、macOS、Linux 的 GitHub Actions。
- 删除与 README 重复的 `INSTALL.md`。

## 1.3.0

- 审查只拦真问题：每条意见标明触发方式（observed：真实运行或已有证据中出现；reachable：正常使用会遇到）。刻意构造的边角场景放进「已知限制」，不标严重度，不进返修。
- 主控定夺时按返修门槛筛选：阻断级、observed 的失败、reachable 且违背要求的问题、测试被改弱。
- 新设置 `review_rounds`（默认 2）：超过这个轮数只修阻断级和 observed 的问题，仍不收敛就停下来重新看方案。
- 计划加入「合入指标」：需要真实运行的阶段事先定好指标、对比基线和快速检查子集，比基线明显更好且无新阻断就合入。
- 审查方优先建议删掉猜测性的逻辑，而不是再加特例。

## 1.2.0

升级提示：早期版本可能写入了全局 `sandbox_mode = "danger-full-access"`。插件已不再需要它。如需恢复沙箱，可删除该行或从 `config.toml.bak-*` 备份恢复。安装脚本保留现有值。

- 加入需求、设计、计划、恢复和验收的完整工作流、命令与文档审查。
- 区分阶段受审内容和主分支合入结果，记录实际合入提交。合入锁支持等待及分支核对。
- 合入提交固定使用已验证的树，验证期间发生改动会使缓存失效。首次失败而重跑通过的审批绑定本次检查记录。
- 加强运行和全量测试进程的锁保护，恢复中断运行携带的补充说明。
- 差异补审以本阶段既有的成功审查为起点，争议单独传递，旧布局索引仅列出有运行记录的阶段。
- 启动失败后重送补充说明，从日志恢复会话 ID，并在重复启动时报告持有进程。锁状态显示存活情况，异常后继续保护仍在运行的子进程。
- 合入摘要分别报告事务、实际阻断项和重跑审批。遇到冲突时指出如何撤销、解决并补审。
- 统一文档审查摘要和路径转义，统计中英文严重度标签，补充说明接受未补零的编号。
- 合入续做在缺少自动合并树时重新核对基线，收尾执行 `commit-msg`，仅落盘锁的事务也能按分支恢复。
- Unix 锁把中断转给受保护进程。锁记录开机时间，支持检查并清理残留锁，持久事务锁单独显示。
- 重跑审批接受 Markdown 中的完整令牌。安装只启用子代理，旧布局保留未运行的任务，`config unset` 拒绝多余参数。
- 缺失原始合并树时须撤销重做。安装验证 TOML 后才写入，支持点号键和引号键。Windows 按开机时间识别旧锁，重跑审批拒绝带后缀的令牌。
- 核验原始合并树对象。事务日志丢失但有待提交合并时支持按分支撤销。Windows 清理旧锁前核对进程身份，旧版 Python 仅提示手动设置。
- 无法查询 Windows Job 时保留锁。无日志的撤销重试先复位阶段再释放锁。重跑审批仅接受行尾、空白、竖线或反引号作为令牌结束符。

## 1.1.0

- 新增阶段状态索引、运行快照和日志，保留对旧扁平运行目录的读取。
- 支持任务说明的文件归属预检、补充说明流转和 Codex 停工判定。
- 独立审查固定快照版本，支持差异补审和开放争议复核。
- 合入事务可续做、提交或撤销。全量测试使用本机独占锁，支持配置 `CL_RERUN` 并分别记录结果。
- 修复含空格和中文的配置路径，加入基于临时 Git 仓库和假 Codex 的 Bash 测试。

## 1.0.0

- 从 skill 迁移为插件，提供设置与命令入口。
- 支持独立 worktree 编码、新会话审查、可配置的 Claude 并行审查和主工作区合入验证。
