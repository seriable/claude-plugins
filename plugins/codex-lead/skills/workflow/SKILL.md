---
name: workflow
description: 主控 + Codex 的完整工程流程，适用于任何 git 项目：需求 → 设计 → 计划 → 实现 → 审查 → 合入 → 验收。Claude 是主控，写需求/设计/计划、拆阶段、核实审查意见、决定合入；Codex（无沙箱、最多 3 个子代理）在独立 worktree 写代码；主控写的文档由 Codex 只读审查，代码由新的 Codex 会话和若干 Claude 审查员并行审查；争议交用户裁决。用于写较多代码的功能或阶段任务，或用户说「让 codex 做」「驱动 codex」「你主控」时。
---

# 主控 + Codex 工程流程

## 0. 角色与原则

- **主控（Claude）**：和用户澄清需求，写需求、设计、计划、任务说明、验收记录；核实所有审查意见；决定返修与合入；向用户汇报。
- **Codex**：在独立 worktree 写代码和测试，最多 3 个子代理；也作为独立审查者，用全新会话只读审查。
- **Claude 审查员**：插件的 `codex-lead:reviewer` 子代理，每轮按设置 `reviewers` 并行开 N 个，各看一个角度。
- **用户**：确认需求和验收；裁决争议；决定范围变化。

原则：
1. **作者不审自己的产物。** 按每次运行实际写入的角色决定谁来审（第 5 节）。
2. **主控定夺，驳回可复核，争议不循环。** 驳回写理由；同一争议固定编号，原提出方回应一次，仍有分歧交用户；open 的争议阻止合入。
3. **用户决定需求。** 需求标明来源（user / ai）；用户的需求 AI 不能替换；关卡与用户需求冲突时以用户为准。
4. **状态文件只是索引。** 恢复时以 git、运行记录、进程状态为准。
5. **只修影响真实运行的问题。** 其余记为已知限制。

**阶段名在项目内唯一**：完整路径用 `<功能>-s<N>`（例如 `login-s1`），quick 路径用一个描述性的名字；运行目录、分支、争议编号都以阶段名区分。

下文 `<skill>` 指本文件所在目录（加载时显示的 Base directory，即插件的 `skills/workflow`），`<runs>` 指 worktree 根目录下的 `_runs`，`<sd>` 指 `<runs>/<stage>/`。脚本都是 bash（Windows 用 Git Bash），必须在**项目目录里**运行；最后一行是 `key=value` 摘要，值里的空格和 `%` 已做百分号编码（例如 `%20`），复制路径前先还原。

## 1. 命令、设置与准备

用户输入的命令（插件提供）：

| 命令 | 作用 |
|---|---|
| `/codex-lead:plan <功能>` | P1–P3：需求 → 设计 → 计划 |
| `/codex-lead:stage <阶段> [--quick]` | P4：开一个阶段 |
| `/codex-lead:resume [<阶段>]` | 从断点继续 |
| `/codex-lead:accept <功能或阶段>` | P7：验收 |
| `/codex-lead:status` | 只汇报进度 |
| `/codex-lead:config` | 设置：`reviewers`（每轮并行的 Claude 审查员数，默认 1）、`review_lang`、`review_rounds`（完整返修的轮数，默认 2） |
| `/codex-lead:setup` / `:init` | 每台电脑 / 每个项目一次 |

设置分层（后者覆盖前者）：内置默认 → 用户设置 `~/.codex-lead/settings.env` → 项目 `config.env` → `local.env` → 环境变量。开工前运行 `bash <skill>/scripts/config.sh` 看当前值。

**每台电脑一次**：`bash <skill>/scripts/setup.sh --apply`（开 Codex 子代理，先备份；不改全局沙箱设置）。Codex 的登录和模型提供方由用户配置，不碰账号和密钥。

**每个项目一次**：`bash <skill>/scripts/setup.sh --init [--wt-root <纯英文目录>]`，生成 `.claude/codex-lead/`：
- `config.env`：基线分支、安装、类型检查、格式检查、全量测试、`CL_RERUN`（全量失败后的重跑命令，可空）、新 worktree 的额外准备、实现笔记文件。自动识别 pnpm/npm/yarn、Cargo、Go、Python，生成后核对并告诉用户。
- `project.md`：设计依据、测试前缀、给 Codex 的规则、主控规则（如已批准的真实调用）、本项目经验。和用户一起填，不要凭空编写。主控每次开工前读它。

## 2. 选路径

| 情况 | 路径 |
|---|---|
| 新功能、跨多个模块、需求不清楚、要拆成多个阶段 | **完整路径**：P1 需求 → P2 设计 → P3 计划 → 每个阶段 P4–P6 → P7 验收 |
| 单个模块的修复或小改动、需求已经明确 | **quick 路径**：直接 `stage --quick`，验收标准写在任务说明里，P7 只在说明末尾的表里记结果 |

选 quick 时告诉用户理由；拿不准就问。

## 3. P1–P3 需求、设计、计划

文档放在 `docs/codex-lead/<功能>/`，随仓库提交（项目另有文档位置时按 project.md）。

**P1 需求**
1. 和用户澄清：目标、使用场景、规则、范围、不做什么。用户说的规则原样记下，标 `user` 并附原话；主控补全的标 `ai`，作为建议。
2. 用 `templates/requirements.md` 写文档。每条需求都有可观察的验收标准 AC。
3. 交 Codex 只读审查：`bash <skill>/scripts/doc-review.sh <功能>-req-cr1 requirements <文档> [--related "<路径>"]`（后台运行）。
4. 核实意见（同第 5 节第 3 步），改文档，处理记录写进 `<runs>/docs/<功能>-triage.md`。
5. 把需求摘要、AI 补的建议、「待用户决定」交给用户。**用户确认前不进入 P2。** 文档里写明确认日期。

**P2 设计**：用 `templates/design.md`，每节标明覆盖的 R；交 `doc-review.sh ... design`；关键决策和争议交用户。

**P3 计划**：用 `templates/plan.md` 拆阶段，写清每个阶段负责的文件、依赖、可并行组、覆盖的 AC、测试前缀；交 `doc-review.sh ... plan`，重点查同组归属重叠和依赖顺序。

审查文档时也遵守第 5 节的争议规则：第二轮起用 `--disputes <文件>`，文件里**只放复核者是 Codex、还没回应过的 open 争议**（编号 `D-<功能>-<req|design|plan|acc>-NN`，记在 `<runs>/docs/<功能>-triage.md`）。

**提交文档**：P3 定稿后、开第一个阶段之前，把 `docs/codex-lead/<功能>/` 提交到基线分支（worktree 从基线分支切出，没提交的文档 Codex 看不到）。P7 用户确认后同样提交 `acceptance.md`。任务说明里用 worktree 内的路径引用 requirements.md（AC 的正文在那里）。

## 4. P4 实现

1. **建 worktree**（每个阶段一个分支、一个 worktree）：
   ```sh
   bash <skill>/scripts/new-worktree.sh codex/<stage-slug> <dir-name> --stage <stage> [--feature <功能>] [--depends <a,b>]
   ```
2. **写任务说明**：用 `templates/brief.md`，贴入 project.md 的「给 Codex 的规则」。全量测试命令一律写成 `bash '<skill>/scripts/lock.sh' run full-suite -- <CL_TEST>`（`<skill>` 换成实际路径，保留引号：安装路径可能含空格），主控自己在 worktree 或验收时跑全量也一样。必须写清：读哪些文档和代码、目标、交付物、验收标准（完整路径引用 plan.md 的 AC；quick 路径填 Acceptance 表）、测试前缀；**May modify** 一行写成逗号分隔的路径模式（脚本据此登记归属）；Must not modify 写明归别的阶段的文件；子代理分工（主线程先做共享部分，再按文件归属分给最多 3 个子代理，能并行就开满）；实现笔记的位置和编号。然后登记：`bash <skill>/scripts/brief.sh <stage> <文件>`。
3. **运行**（后台，等完成通知，不要轮询）：
   ```sh
   bash <skill>/scripts/run-codex.sh <stage> <dir-name> --brief <sd>/brief.md
   bash <skill>/scripts/run-codex.sh <stage>-r1 <dir-name> --brief <返修说明> --resume <session-id>   # 返修续接
   ```
   - 续接只用明确的会话 ID，绝不用 `resume --last`。
   - 摘要里 `main_changed=1` 表示运行期间主仓库被改动，先查清楚是谁改的。
   - `exit=75 reason=running`：这个阶段的 Codex 还在运行，等它结束，不要再起一个。
4. **补充说明**：运行中途想到的要求，不要另写文件了事，一律 `bash <skill>/scripts/addenda.sh add <stage> <文件>`。下一次运行会自动带上（pending → included）。运行结束后逐条核对有没有落实：`addenda.sh confirm <stage> <NN>`，或 `addenda.sh defer <stage> <NN> "<理由>"`。还有 pending / included 的补充说明，阶段不能合入。
5. **停工**：脚本按运行前后的快照和退出码判定 `stalled`（没有改动或非零退出）。处理：用 `templates/resume-stalled.md` 续接一次；仍不动就由主控接手实现（本轮写入者记为 lead），提交信息标「（主控实现）」。有改动但缺交付物的，由主控判断是续接还是接手。
   - **主控接手时记录写入者**：开始前 `snapshot.sh <stage>` 记下起点，改完再快照，然后 `state.sh set <stage> lead_patch '{"from":"<起点>","to":"<终点>"}'`。审查时让 Codex 签核这段差异：起点是本阶段登记过的审查版本时用 `codex-review.sh ... --since <起点>`；否则（脚本会拒绝未登记的起点）做一次完整审查，用 `--focus` 列出主控改过的文件（只列文件，不写结论）。
6. **中断**（对话结束、机器重启）：见第 8 节「恢复」。

## 5. P5 审查（多方并行，主控定夺）

每一轮（首轮和每次返修后）四步。第 1 步的各方审查和第 2 步的主控审查**同时进行**。

**审查方按本轮实际写入者决定：**

| 本轮写入者 | 审查方 |
|---|---|
| 只有 Codex | 新的 Codex 会话 + N 个 Claude 审查员 + 主控 |
| 含主控（接手或补丁） | 新的 Codex 会话签核主控写的部分 + N 个 Claude 审查员；主控做集成决定，但不签核自己的补丁 |

**第 1 步：启动独立审查**（后台）。
- **1a. Codex**：
  ```sh
  bash <skill>/scripts/codex-review.sh <stage>-cr<N> <dir-name> --brief <sd>/brief.md \
    [--docs "<设计文档>"] [--focus <重点.md>] [--since <上一轮 reviewed_commit>] [--triage <只含指派给 Codex 的争议的文件>]
  ```
  - 脚本先给 worktree 做快照，记为本轮的 `reviewed_commit`；`--since` 只审上一轮之后的差异；`--triage` 传的文件由主控从 `triage.md` 摘出：**只含复核者是 Codex、仍 open、还没回应过的争议**，不要直接传整份 `triage.md`。
  - `--focus` 只写「请重点看哪里」，不写主控的结论。
- **1b. Claude 审查员**：读设置 `reviewers`（N）。N ≥ 1 时在**同一条消息里**用 Agent 工具并行启动 N 个 `codex-lead:reviewer`（`run_in_background: true`），每个一个角度：设计与任务说明的符合度（含范围）、并发 / 超时 / 错误处理 / 边界、测试是否真测到行为及固定结果有没有被重新生成、本阶段特有风险。N 大于角度数时按模块细分。提示里只写：任务说明路径、设计文档、worktree、**受审快照**（本轮 `reviewed_commit`）和**比较基线**（首轮是阶段分叉点 `git merge-base <基线分支> <reviewed_commit>`；返修轮是上一轮的 `reviewed_commit`），要求它审 `git diff <比较基线> <受审快照>`；还有角度、语言，以及第 3 步里指派给它的 open 争议（只给它自己提出的那些）；**不写主控的判断**。结果存为 `<sd>/reviews/cr<N>-claude-<i>.md`。
- **1c. 归属预检**：`bash <skill>/scripts/owns-check.sh <stage>`，越界文件作为一条意见进入第 3 步。

**第 2 步：主控自己审查**，不用等。读运行总结、`git status` 和 diff 范围；读核心代码（语义、并发、超时、边界、确定性、错误可见性、测试是否测到行为）；在 worktree 里自己跑测试。计划（或任务说明）定了「合入指标」里的快速检查时，每轮都在受审版本上跑一次（真实调用按 project.md 的授权范围），结果和对比基线一起写进 `triage.md` 本轮的开头；快速检查里出现的失败按 observed 处理。快速检查要从 worktree 运行时，跑完前不要续接写代码的会话，以免检查到一半代码变了；结果和产物写到 worktree 之外（例如 `<runs>/<stage>/evals/`），否则 worktree 里多出的文件会让同时进行的审查判定快照已变而作废。

**第 3 步：核实并合并意见。** 所有意见都是线索。先去重（多方提到的同一问题可信度更高），再逐条写进 `<sd>/triage.md`（`templates/triage.md`），每条标明触发方式（observed / reachable / constructed，以主控核实的为准，不照抄审查方的标注）：
- **只拦真问题。** 审查方总能构造出新的边角场景；每轮都去修，阶段就永远收不了尾。进入返修的只有：
  - 阻断级问题：崩溃、数据丢失、安全；
  - observed：真实运行、日志、已有测试里已经出现的失败；
  - reachable 且违背任务说明或用户要求的问题；
  - 测试被改弱，或因错误原因通过。

  constructed 的一律记为**已知限制**，写进实现笔记，不返修。
- **收敛**：超过设置 `review_rounds`（默认 2）的轮次，只有阻断级和 observed 的问题进入返修。仍不收敛时停下来重新看方案（往往是代码在猜测本该由模型或用户决定的东西，应当删掉而不是继续打补丁），把情况和建议告诉用户。
- **以验收指标为准**：离线测试全绿不等于可用。需要真实运行才能验证的阶段，计划时就定好指标和对比基线（例如主分支在同一批用例上的结果）。合入看这些指标：比基线明显更好、没有新的阻断项，就合入，剩下的问题作为后续小项。
- **采纳**：读代码或做实验确认存在，且符合上面的返修门槛。
- **驳回**：误报、超出范围或只是风格；写理由。被驳回的 major 意见，或审查方在复核中反驳的，转为争议。
- **存疑**：无法确认但可能严重的，要求补一个能证明行为的测试。

**争议**：编号 `D-<stage>-NN`，记录原意见与证据、主控理由、复核者（默认原提出方）、复核者的一次回应、状态（open / agreed / user-decided）。
- **分派**：下一轮只把「复核者是它、还没回应过」的 open 争议交给对应的审查方——Codex 的用 `--triage` 传一份只含这些条目的文件；Claude 审查员 i 的写进第 i 个审查员的提示（下一轮 N 变小时，单独为它启动一个只做复核的审查员）。已回应或已关闭的不再传。
- 复核者回应后仍有分歧，交用户裁决并记下用户原话。后续轮次再报同一问题归到原编号；只有新证据或受审内容实质变化才重开。改了别的阶段负责的文件，要那个阶段的主控同意或用户裁决；「合并不冲突」不够。

所有审查方都没有采纳或存疑的意见、且没有 open 的争议，本轮才算通过。记为已知限制的不影响通过。

**第 4 步：返修。** 用 `templates/review.md` 写合并后的意见（现象、要求的语义、要补的测试），只转核实过的结论，不转审查原文；续接写代码的会话。返修后回到第 1 步，用 `--since` 审新增差异。

## 6. P6 合入（独占主仓库的事务）

```sh
bash <skill>/scripts/merge-verify.sh [--wait <秒>] codex/<stage-slug>   # 加锁 → wip 提交 → merge --no-commit → 安装 / 类型 / 格式 / 全量测试
bash <skill>/scripts/merge-finish.sh commit "<提交信息>" codex/<stage-slug>   # 或 merge-finish.sh abort codex/<stage-slug>；两者都释放锁
bash <skill>/scripts/merge-verify.sh --resume codex/<stage-slug>        # 事务中断后继续
```

- **合入前先自查**（不加锁）：没有 pending / included 的补充说明（`addenda.sh list`），`triage.md` 没有 open 争议，本轮审查已通过。计划定了「合入指标」的，还要在待合入的版本上跑完整评测，把结果和基线对比写进 `triage.md`；没达到合入条件就不合入，回到返修或告诉用户。
- 锁从 `merge-verify.sh` 开始一直持有到 `merge-finish.sh`；其他阶段的合入和全量测试会排队。`--resume`、`commit`、`abort` **一律带上本阶段的分支名**：脚本会拒绝操作别的阶段的事务。遇到「另一个阶段的合入事务正在进行」时，不要去 resume 或 abort 它，用 `--wait <秒>` 排队，或等它结束。**摘要出现阻断项（`needs_delta_review=1`、`blocked=1`）或重跑后仍失败（`rerun_failures>0`；没配 `CL_RERUN` 时看 `first_failures>0`）时，先 `merge-finish.sh abort <本阶段分支>` 释放锁、退出合并状态**，处理完再重新 `merge-verify.sh`；不要占着锁去返修或补审。摘要里 `txn=0` 表示预检就被拦下、没有开始事务，这时不需要 abort，直接处理阻断项。唯一的例外：`rerun_approval=missing`（首次失败、`CL_RERUN` 重跑通过，缺的只是审批）且没有其他阻断项时，保留事务，主控把脚本打印的审批串（`CL_RERUN: approved <候选树> …`，绑定了本次候选版本和两次测试记录）原样写进 `triage.md` 的某一行，旁边写上证据和决定，再 `merge-finish.sh commit`。旧的审批行对新的候选版本无效。
- 全量测试只保留首次结果；配置了 `CL_RERUN` 时自动重跑一次，摘要给出 `first_failures` 和 `rerun_failures`。**首次失败而重跑通过的，主控要在 `triage.md` 里记录证据和决定才能提交**；不要把单个文件单独重跑通过当作通过。
- 摘要里的阻断项必须先处理：
  - `needs_delta_review`：阶段自己的待合入内容和 `reviewed_commit` 不同（审查后又改过）。处理：`merge-finish.sh abort` → 按第 5 节用 `--since <reviewed_commit>` 补审新增差异 → 重新 `merge-verify.sh`。
  - `merge_differs=1`：合并结果和受审内容不同，因为主干前进了。这只是提示，不阻断；主控判断别的阶段的改动是否影响本阶段的结论（全量测试已在合并结果上跑过）。
  - 冲突解决：合并时有冲突、由人解决的文件，这些内容没人审过，脚本会列出并阻断。处理：abort → 把主干合进阶段分支并解决冲突 → 补审冲突解决的部分 → 重新 `merge-verify.sh`。
  - `blocked`：真正的阻断项——未处理的补充说明、open 争议、冲突、重跑后仍失败、主工作区不干净（注意主仓库里未提交的 `docs/codex-lead/` 草稿也会挡住合入，先提交）。缺 `CL_RERUN` 审批不算在内，看 `rerun_approval`。
  - **提交钩子**：合入时的 wip 提交会触发项目的 pre-commit 钩子。格式化类钩子会改写受审内容，导致 `needs_delta_review=1`；钩子失败则合入中止。审查前先在 worktree 里跑一遍钩子（或先提交一次），可以避免多一轮补审。
- **并行阶段**：一个阶段合入后，其余阶段先把主干合进自己的分支（记录 `verified_main`），主控判断哪些审查结论需要更新，在合并后的代码上重新跑全量。
- 提交信息：`feat(<模块>): <阶段> <要点>（Codex 实现，主控审查；N 测试通过）`；主控接手的标「主控实现」；项目有规范时按 project.md；末尾加对话要求的署名行。

## 7. P7 验收

完整路径用 `templates/acceptance.md`，写 `docs/codex-lead/<功能>/acceptance.md`；quick 路径直接填 `<sd>/brief.md` 末尾的 Acceptance 表（状态、证据、版本、环境几列），审查时把这个文件交给 `doc-review.sh ... acceptance`。在主干上逐条核对 AC：
- 状态只有四种：**通过 / 失败 / 未验证 / 用户批准延期**；每条写版本（提交号）、环境、证据。没有证据不能写通过；只有离线证据的写明只覆盖离线。
- 需要真实运行的（付费模型、设备），按 project.md 里用户批准的范围执行；超出范围先报预计用量等用户同意；没验的保留「未验证」。
- 交 `doc-review.sh <名称>-acc acceptance <文件>` 审查，核实后交用户确认。
- 失败的 AC 回到 P4 修复，保留原编号；只有用户决定改变范围时才改需求。

## 8. 恢复

清空对话、中断、换机器后，用 `/codex-lead:resume` 或按下面做：
1. `bash <skill>/scripts/state.sh list` 看索引（旧的平铺 `_runs/<stage>.*` 显示为 legacy）。
2. 逐个核对真实状态：worktree 的 git 状态；是否已合入（state 的 phase 是 merged 或 accepted，且 `merge-finish.sh` 记录的合入提交 `merged_commit` 是基线分支的祖先；索引说已合入但核对不上的，按未合入处理并修正索引；不要用 `git branch --merged`，刚切出的空分支也会被它当成已合入）；`<sd>/logs/` 里最近一次运行的 exit 和 last；记录的包装进程 pid（这是 Windows 原生 pid，用 `bash <skill>/scripts/lock.sh _alive <pid>` 查：0 在，1 不在，2 无法确认；不要用 `kill -0`）和阶段的 Codex 进程锁（锁名是 `state.sh get <stage> runs` 里最后一次运行的 `process_lock`，用 `lock.sh status <锁名>` 看 `alive=`；锁已不存在等同于 false）——任一为 true，当作仍在运行；都为 false 就是运行中断。`alive=unknown` 且日志不再增长、任务管理器里也没有对应的 codex 进程时，告诉用户核对结果，经同意后 `lock.sh clear <锁名> --force` 清掉过期锁。合入事务锁（`merge-*`）显示 `alive=n/a persistent=1`，不看 alive，用 `merge-verify.sh --resume <分支>` 或 `merge-finish.sh abort <分支>` 处理。与索引不一致时以核对结果为准，用 `state.sh set` 修正。
3. 下一步：还在运行 → 只挂监视（一个等待 last 文件出现或日志停止更新的后台命令）；运行中断 → 用 `templates/resume-interrupted.md` 续接原会话（会话 ID 用 `bash <skill>/scripts/state.sh get <stage> runs` 取：它会在包装进程被结束、`.session` 缺失时从 `<sd>/logs/<run>.log` 的 `session id:` 行补记）；拿不到原会话 → 用 `<sd>/brief.md` 加当前 diff 开新会话；stalled → 第 4 节第 5 条；有补充说明待处理 → 第 4 节第 4 条；待审查 → 第 5 节；合入事务中断 → `merge-verify.sh --resume <本阶段分支>`。
   - 还要看前段：`docs/codex-lead/*/` 里状态不是「用户已确认」「主控定稿」的文档，以及 `<runs>/docs/` 里只有 prompt 没有报告的文档审查，一并列出。
4. 动手前先用一张表告诉用户核对结果和下一步；合入、真实付费调用先等用户同意。
5. 跨机器恢复需要把 worktree 和 `<runs>` 一起迁移。

## 9. 硬规则

- **Codex 不调用真实付费模型或付费服务**：一律用脚本化或模拟的输出。
- **主控调用真实模型或付费服务前先看授权**：看 project.md 里有没有写明用户已批准的范围。没写，或会超出批准范围，就先报预计用量，等用户同意。
- **不碰密钥和私人信息**：
  - 不读、不打印 `.env`、密钥文件、凭据文件的值；
  - 需要展示日志时先打码，例如 `sed -E 's/sk-[A-Za-z0-9._-]+/sk-***/g'`；
  - 不把用户邮箱等私人信息发给外部服务。
- **Codex 只改它的 worktree**：不提交、不切分支、不 push、不 reset。
- **不替用户决定产品范围**：范围变化先问用户。
- **项目自己的硬规则**写在 project.md，例如共享设备只能独占使用、某个服务同时只能起一个实例；同样必须遵守，并写进任务说明。

## 10. 通用经验（踩过的坑）

- **合入前必须在主仓库验证**：worktree 和主仓库的环境可能不同。例子：主仓库路径有中文，拼成 `file://` 地址导入时中文被转成百分号编码，测试加载失败；在英文路径的 worktree 里却全部通过。
- **检查命令别加静默参数**：例如 `pnpm -s typecheck` 会把 tsc 的报错藏起来，曾经漏过一个类型错误。
- **全量测试不要遇错即停**：例如 pnpm 用 `pnpm -r --no-bail test`，cargo 用 `--no-fail-fast`，否则统计不完整。
- **返修轮只跑定向测试，但改动面大的阶段例外**：
  - 平时每轮只跑受影响包的测试，全量留到合入时跑，节省时间。
  - 阶段跨很多模块时（例如改了公共类型、共享配置、全局常量），最后一轮返修要让 Codex 自己跑一遍全量，包括类型检查和格式检查，全绿再交回。否则合入时才发现别处的回归，要多来回一次。
  - 并行阶段：先合入一个后，把主干合进另一个的分支，再让它在合并后的代码上跑全量。
- **固定结果不许重新生成来掩盖回归**：黄金文件、测试向量、快照这类「必须一字不差」的测试失败时，要改代码让旧结果重现，不能重新生成期望值。合入前用 `git diff main -- <向量/示例/快照路径>` 核对。
- **不许削弱反例测试**：接口或契约变了，旧测试要跟着改，但原来要拦住的错误场景必须保留，并断言新的正确行为。审查时看一眼被改的旧测试，有没有删掉反例、放宽断言或换掉触发条件。任务说明里也写上这一条。
- **测试临时目录**：测试在源码目录里建临时目录时，被中断的运行会留下文件，进而被 wip 提交带进分支。要求测试用系统临时目录，或把这类目录加进 .gitignore。
- **审查结论按「是否影响真实运行」筛选**：独立审查会不断挑出离线后备路径或人为构造的极端情况。只修影响真实运行的，其余记为已知限制，否则精力会花在用户碰不到的地方。
- **Windows 沙箱**：`unelevated` 模式会拦子进程，vitest、esbuild、浏览器都跑不了。所以插件运行 Codex 时自己带 `--dangerously-bypass-approvals-and-sandbox`（只作用于这次调用，不改全局配置），靠任务说明的约束和主仓库改动检查来兜底。
- **试沙箱不花钱**：`codex sandbox <命令>` 可以不调用模型直接试沙箱行为。
- **浏览器**：在受限环境里启动浏览器要加 `--no-sandbox`；Playwright 默认已经加了。
- **中文被替换成问号**：Codex 在 Windows 上写中文时，可能把说明文字写成 `????`。审查时要专门搜一下；会交给模型或用户看的文字，最好加一个测试，禁止出现问号占位。
- **Windows 上用 Python 改代码**：
  - 普通字符串里的 `\b`、`\n` 会变成退格、换行等控制字符写进代码，读写时换行符也可能被改。
  - 替换内容用 raw 字符串（`r'...'`），用 `open(..., newline='')` 读写。
  - 改完用 `grep -n $'\x08'` 查一下有没有混进控制字符。
- **Codex 停工**：Codex 偶尔只给计划或什么都不改就结束；见第 4 节。
- **审查要独立**：
  - 审查用全新会话。续接写代码的会话去审，它会为自己的实现辩护。
  - 给审查者的提示里只放任务说明和设计文档，不放主控的判断，否则它只会附和。
- **审查只读靠检查兜底**：审查也在无沙箱下运行（Windows 沙箱会拦它跑测试），靠提示约束和 `codex-review.sh` 的前后对比来发现越界。
  - 审查者跑测试时生成的、没被 gitignore 的文件，也会被当成越界改动报出来。看清是不是这种情况再处理。
- **并行阶段**：
  - 先合入的阶段进主干后，把主干合进还在返修的分支，再给返修说明，让 Codex 直接用上别的阶段的成果。
  - 实现笔记编号必然冲突，合并时按顺序重排。
  - 各阶段要在说明里写明哪些文件归别人改。
- **审查质量门要看「误判」**：评估指标可能把正常结果判成不合格，比如不考虑样本量、把噪声算进去、公式本身有上限。要让子代理做实验验证，而不是只读代码；修好后要核对阈值没有被放宽。
- **新 worktree 要先装依赖**：`new-worktree.sh` 会执行 `CL_INSTALL` 和 `CL_POST_WORKTREE`。

项目专属的经验写进该项目的 project.md，不写在这里。

## 11. 向用户汇报（用用户的语言，简短）

每个阶段合入后说清：
- 做了什么；对应哪些 AC；
- 测试数字（主干总数、本阶段新增；首次失败与重跑的情况）；
- 返修了几轮，各是什么问题；
- 各审查方（Codex、每个 Claude 审查员）各提了几条，采纳、驳回、存疑各几条；有没有主控漏掉、靠审查员才发现的问题；
- 争议项：编号、双方理由、需要用户裁决的单列出来；
- 补充说明：哪些已落实、哪些延期；
- Codex 的 token 用量（写代码和审查分开算）；
- 下一步。

如实报告：没跑的、跳过的、因环境跳过的、未验证的都要说明；不要把 worktree 里的结果说成主干的结果。
