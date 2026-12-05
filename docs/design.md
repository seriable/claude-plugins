# codex-lead 2.0 设计（第 2 版：已按 Codex 设计审查 cr1 修订）

修订记录：第 1 版经 Codex 只读审查提出 12 条意见和 4 条删减，主控核实后全部采纳，处理记录见 `docs/design-cr1-triage.md`。

## 1. 目标与原则

把 codex-lead 从「写代码 → 审代码 → 合入」扩展为覆盖需求到验收的流程，并让中断恢复、合入和测试结论可信。

1. **作者不审自己的产物。** 每轮按实际参与写入的角色决定审查方，而不是按阶段的名义作者。
2. **主控定夺，驳回可复核，争议不循环。** 驳回要写理由；同一争议用固定编号，原提出方回应一次，仍有分歧就交给用户，等待期间该项不能放行。只有出现新证据，或受审内容有实质变化时才重开。
3. **用户决定需求。** 需求标明来源（user / ai）。用户需求不能被 AI 替换；关卡和用户需求冲突时以用户为准。
4. **状态文件是索引，不是唯一依据。** 恢复时以 git、运行记录和进程状态为准，状态文件只用来快速定位。
5. **只修影响真实运行的问题。** 其余记为已知限制。

## 2. 生命周期

| 阶段 | 产物 | 作者 | 审查 | 放行 |
|---|---|---|---|---|
| P1 需求 | `requirements.md`：R-编号、来源、验收标准 AC-编号 | 主控（与用户对话） | Codex：遗漏、矛盾、不可验证的 AC、AI 是否改动了用户需求 | **用户确认后才进入 P2** |
| P2 设计 | `design.md`：每节标明覆盖的 R | 主控 | Codex | 主控；关键决策和争议交用户 |
| P3 计划 | `plan.md`：阶段、文件归属、依赖、可并行组、每阶段的 AC | 主控 | Codex：归属冲突、依赖顺序 | 主控 |
| P4 实现 | 任务说明（含归属）、worktree 改动 | 写说明：主控；写代码：Codex（最多 3 个子代理），或由主控接手 | 无 | 自动 |
| P5 审查 | 审查报告、`triage.md` | Codex 新会话 + N 个 Claude 审查员 + 主控，并行 | 争议按第 3 节处理 | 主控；争议由用户决定 |
| P6 集成 | 合入验证记录 | 脚本（独占主仓库） | 无 | 主控（见第 6 节） |
| P7 验收 | `acceptance.md`：每条 AC 的状态 | 主控 | Codex：结论有没有证据支持 | **用户确认** |

**小改动走 quick 路径**：没有 P1–P3。用一个阶段名加一份任务说明直接开始，验收标准写在说明里。P7 只在说明末尾的验收表里记录结果。

**验收状态**：通过 / 失败 / 未验证 / 用户批准延期。每条都要记录版本（提交号）、环境和证据（测试名、日志、评测记录、截图）。
- 失败：回到 P4 修复，保留原来的 AC 编号。
- 未验证：预算、设备或环境不足时保留这个状态，不能写成通过。
- 只有用户决定改变范围时，才新增或修订需求。

**轮次和耗时**：从运行日志和 `triage.md` 里汇总，不单独维护统计文件，也没有单独的复盘阶段。

## 3. 审查与争议

**每轮按实际写入者决定谁审：**

| 本轮写入者 | 审查方 |
|---|---|
| 只有 Codex | 新的 Codex 会话 + N 个 Claude 审查员 + 主控 |
| 有主控（接手或补丁） | 新的 Codex 会话签核主控写的部分，Claude 审查员照常审。主控可以做集成决定，但不能签核自己的补丁 |
| 主控写的文档（需求、设计、计划、验收） | 新的 Codex 会话，只读 |

**审查对象要固定。** 每轮审查前，脚本把 worktree 做成一个快照提交，记为 `reviewed_commit`。合入时，如果待合入内容和 `reviewed_commit` 不一样（审查后又改过），多出来的差异必须补审；主干在审查后前进只给出提示（`merge_differs=1`），由主控判断；冲突解决的部分必须补审。

**只读边界。** 审查者不修改 worktree 和主仓库，实验在系统临时目录里做。脚本在审查前后对比 worktree，用来发现越界，但这只能发现一部分，不能保证真的只读。文档里要如实写明这一点。

**争议。** 写在 `triage.md` 里，每条一个固定编号 `D-<stage>-NN`，内容包括：
- 原意见和证据（来源：codex、claude-i 或主控）；
- 主控的结论和理由；
- 指定的复核者（默认是原提出方）；
- 复核者的回应：同意，或反驳加证据，只回应一次；
- 状态：open、agreed 或 user-decided（写明用户的决定）。

规则：
- open 的争议会阻止合入。
- 后续轮次再报同一个问题时，归到原编号下，不新开编号。
- 只有出现新证据，或受审内容有实质变化时才重开。

**文件归属例外**：改了别的阶段负责的文件，需要那个阶段的主控记录同意，或者由用户决定。只证明「合并不会冲突」不够。

## 4. 并行阶段

- 主控管理 1–3 个阶段，不做自动调度。
- 每个阶段记录它依赖哪些阶段，以及验证时基于主干的哪个提交（`verified_main`）。
- 一个阶段合入后，其余阶段先把主干合进自己的分支。主控判断哪些审查结论需要更新，最终要在合入时的版本上重新验证。

## 5. 文件与状态

项目仓库里（提交）：`docs/codex-lead/<feature>/{requirements,design,plan,acceptance}.md`。quick 路径不需要这些文件。

运行目录 `<runs>/<stage>/`（不提交）：
```
state.json        索引（由脚本写，主控不手改）
brief.md          任务说明
addenda/NN.md     补充说明
reviews/        crN-codex.md、crN-claude-i.md、design-crN.md
triage.md         处理记录与争议
logs/             每次运行的 prompt、log、last、session、exit、pre/post 快照
```

`state.json`：
```json
{
  "stage": "login-s2", "feature": "login", "branch": "codex/login-s2", "worktree": "/path/to/repo-wt/login-s2",
  "phase": "drafted|running|stalled|review|repair|merging|merged|accepted",
  "round": 2,
  "owns": ["src/auth/**", "test/auth/**"],
  "depends": ["login-s1"],
  "runs": [{ "id": "login-s2-r2", "pid": 1234, "started": "…", "ended": "…", "exit": 0,
             "session": "…", "writers": ["codex"], "addenda": ["02"], "pre": "<sha>", "post": "<sha>" }],
  "addenda": { "01": "pending|included|confirmed|deferred", "02": "…" },
  "reviewed_commit": "<sha>", "verified_main": "<sha>",
  "updated": "…"
}
```

- **写入**：同一阶段的读改写用阶段锁串行。写法是先写同目录的临时文件，再改名；改名失败要报错。
- **兼容旧布局**：`<runs>/<stage>.md` 这种平铺文件，`status` 也能识别，显示为「旧布局」。
- **跨机恢复**：需要把 worktree 和运行目录一起迁移。拿不到原会话时，用保存的任务说明加当前 diff 开一个新会话。

## 6. 容错

- **补充说明**：
  - `addenda.sh add` 之后状态是 pending；
  - 启动运行时，所有 pending 的补充说明拼到说明末尾，状态改为 included，并记进这次运行；
  - 运行结束后，主控核对每一条有没有落实，标为 confirmed 或 deferred（deferred 要写理由）；
  - 还有 pending 或 included 的补充说明时，阶段不能进入合入。
- **合入事务**：
  - `merge-verify.sh` 开始时获取主仓库的锁，检查目标分支，并记录待合入的提交；
  - wip 提交失败就中止；
  - 合并和验证完成后不释放锁，直到 `merge-finish.sh commit "<消息>"` 或 `merge-finish.sh abort` 才释放；
  - 异常退出后，可以用 `merge-verify.sh --resume` 从中断处继续。
- **全量测试**：项目里所有全量测试（包括 Codex 在 worktree 里跑的）都通过 `lock.sh run full-suite -- <命令>` 运行，最多同时跑一个。
- **失败结论**：
  - 首次全量的结果要保留；
  - 项目配置了 `CL_RERUN`（例如降低并发后再跑一次全量）时，脚本自动重跑一次，记为「首次失败 N，重跑结果 M」；
  - 不做通用的单个文件重跑；
  - 首次全量失败但重跑通过时，合入要由主控在 `triage.md` 里记录证据和决定。
- **锁**：
  - 用 mkdir 原子创建，记录持有者的 pid、主机、启动时间和命令；
  - 等待可以设超时，超时就报告当前持有者；
  - 只有确认持有者进程已经不存在时才清理；
  - 无法确认时（例如在别的主机上）保留现场信息，交给人工处理；
  - 不按持有时长自动删锁。
- **停工判定**：
  - 运行结束后对比运行前后的快照，再结合退出码和预期交付物判断，不匹配拒绝措辞；
  - 没有改动，或退出码非零：标为 stalled，原因写 no-change 或 exit-N；
  - 有改动但缺交付物：留给主控判断；
  - stalled 时按现有规则续接一次，仍然不动就由主控接手。
- **范围预检**：`owns-check.sh` 对比 diff 和 `owns`，`owns` 来自任务说明的「May modify」一节。越界的文件进 `triage.md`，按第 3 节的文件归属例外处理。
- **路径**：
  - 写配置时一律用单引号序列化；
  - JSON 用 python 按 UTF-8 读写；
  - Git Bash 的 `/c/...` 和 Windows 的 `C:/...` 在边界上统一转换；
  - 测试要覆盖含中文和空格的路径。

## 7. 命令

| 命令 | 作用 |
|---|---|
| `/codex-lead:plan <feature>` | P1：写需求，交 Codex 审查，**停下来等用户确认**。确认后继续 P2、P3，每份文档都交 Codex 审查 |
| `/codex-lead:stage <名称> [--quick]` | 建 worktree，写任务说明（有计划时从计划生成，quick 时由主控直接写），启动 Codex |
| `/codex-lead:resume [<名称>]` | 用 git、日志、进程状态核对后，按下一步调用对应脚本 |
| `/codex-lead:accept <feature 或 stage>` | P7：逐条写 AC 的状态，交 Codex 审查，等用户确认 |
| `/codex-lead:status` | 只汇报 |
| `/codex-lead:config` / `:setup` / `:init` | 已有 |

命令只是入口，规则都写在 `workflow` 这个 skill 里，不在命令里重复。审查和合入暂不单独做成命令，由 workflow 调用脚本完成。

## 8. 设置

保留 `reviewers` 和 `review_lang`。项目配置新增 `CL_RERUN`（全量失败后重跑用的命令，可以为空）。需要真实付费调用的评测按 `project.md` 里用户批准的范围由主控执行，不做成设置项。

## 9. 插件工程化

- `tests/` 下用纯 bash 写测试：
  - 在系统临时目录里建临时 git 仓库，路径带中文和空格；
  - 用一个假的 `codex` 可执行文件模拟运行；
  - 覆盖状态读写、锁（包括持有者已死、等待超时）、补充说明的状态流转、停工判定、合入事务（提交、撤销、续做）、归属检查和配置；
  - `tests/run.sh` 一次跑完全部测试，最后一行输出 `passed=N failed=M`。
- 记录版本号和 `CHANGELOG.md`。

## 10. 路线

| 版本 | 内容 |
|---|---|
| 1.1 | 状态索引和 `resume`、补充说明的状态流转、合入事务锁和全量测试锁、`CL_RERUN`、停工判定、归属预检（归属取自任务说明）、审查固定版本和补审差异、路径处理、脚本测试 |
| 1.2 | P1–P3（`plan`）、P7 验收记录（`accept`），以及 quick 路径的验收表、争议编号与用户裁决、按写入者决定审查方、文档审查入口 |
| 1.3 | 按实际使用情况再加：项目专属的重跑方式、评测接入、轮次汇总 |

## 11. 脚本接口

所有脚本都在项目目录里运行，并 `source env.sh`。
- `<runs>` = `$CL_RUNS`，`<sd>` = `<runs>/<stage>/`。
- 给人看的输出用中文。
- 最后一行是给机器读的摘要，格式为 `key=value`，用空格分隔。
- 退出码 0 表示成功。

| 脚本 | 用法 | 行为 |
|---|---|---|
| `state.sh` | `get <stage> [key]`；`set <stage> <key> <json值>`；`list` | 阶段锁 + 原子写。`list` 也列出旧布局的阶段 |
| `new-worktree.sh` | 现有参数 + `--stage <名称> --feature <f> --depends <a,b>` | 建立 `<sd>`、`state.json`（phase=drafted） |
| `brief.sh` | `brief.sh <stage> <file>` | 把任务说明复制成 `<sd>/brief.md`，从「May modify」一节解析出 owns |
| `addenda.sh` | `add <stage> <file>`；`list <stage>`；`confirm <stage> <NN>`；`defer <stage> <NN> <理由>` | 状态流转见第 6 节 |
| `run-codex.sh` | 现有参数（`--resume`） | 记录运行前快照 → 把 pending 的补充说明标为 included 并拼进说明 → phase=running，记录 pid → 运行 → 记录运行后快照、退出码、会话 → 按停工判定把 phase 设为 review 或 stalled。最后一行摘要包含 `exit`、`session`、`changed`、`addenda_included` |
| `snapshot.sh` | `snapshot.sh <stage>` | 在 worktree 里用临时 index 生成提交（`git commit-tree`），不改分支和真实 index，输出 sha |
| `codex-review.sh` | 现有参数 + `--triage <file>` + `--since <sha>` | 审查前先做快照，写入 `reviewed_commit`。有 `--since` 时只审从该提交到快照的差异。有 `--triage` 时把开放的争议附进提示，要求逐条回应一次 |
| `owns-check.sh` | `owns-check.sh <stage>` | 列出越界的文件 |
| `lock.sh` | `run <name> [--wait <秒>] -- <命令>`；`status [<name>]` | 见第 6 节。机器级的锁目录在 `${CODEX_LEAD_HOME:-~/.codex-lead}/locks/` 下 |
| `merge-verify.sh` | `<branch>` 或 `--resume` | 合入事务的前半段：加锁 → 检查 → wip 提交（失败就中止）→ merge --no-commit → 安装、类型检查、格式检查、全量测试（全量测试走 full-suite 锁）→ 配置了 `CL_RERUN` 就重跑 → 如果待合入内容和 `reviewed_commit` 不一致，提示需要补审 → 有 pending、included 的补充说明，或有 open 的争议时提示阻断。摘要包含 `first_failures`、`rerun_failures`、`needs_delta_review`、`blocked` |
| `merge-finish.sh` | `commit "<消息>"` 或 `abort` | 提交或撤销合并，更新 phase 和 verified_main，释放锁 |
| `config.sh` | 现有 | 不变 |
