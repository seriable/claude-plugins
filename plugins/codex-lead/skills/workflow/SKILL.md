---
name: workflow
description: 主控 + Codex 的完整工程流程，适用于任何 git 项目：需求 → 设计 → 计划 → 实现 → 审查 → 合入 → 验收。Claude 是主控，写需求/设计/计划、拆阶段、核实审查意见、决定合入；Codex（无沙箱、最多 3 个子代理）在独立 worktree 写代码；主控写的文档由 Codex 只读审查，代码由新的 Codex 会话和若干 Claude 审查员并行审查；争议交用户裁决。用于写较多代码的功能或阶段任务，或用户说「让 codex 做」「驱动 codex」「你主控」时。只在当前项目已经用 /codex-lead:on 开启时使用（见正文开头的检查）。
---

# 主控 + Codex 工程流程

## 开始之前：这个项目开了吗

codex-lead 按项目开启，默认关闭。做任何一步之前先运行（在项目目录里）：

```sh
bash <skill>/scripts/config.sh get enabled
```

- 输出 `on`：按本文执行。
- 输出 `off`：**不要使用这套流程**，不建 worktree、不启动 Codex。用一句话告诉用户「这个项目没有开启 codex-lead，输入 `/codex-lead:on` 开启」，然后按平常的方式处理用户的请求。用户直接输入 `/codex-lead:plan`、`:stage`、`:resume`、`:accept` 时也一样，先提示开启，不要替用户开启。只读的 `/codex-lead:status`、`:config`、`:setup`、`:init` 不受影响。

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
| `/codex-lead:usage [<功能或阶段>]` | Codex token 用量汇总（脚本：`usage.sh`） |
| `/codex-lead:config` | 设置：`reviewers`（每轮并行的 Claude 审查员数，默认 1）、`review_lang`、`review_rounds`（完整返修的轮数，默认 2）、`review_format`（代码审查报告格式，默认 json）、`codex_args` / `codex_review_args`（写代码 / 审查的 Codex 运行额外带的参数，如 `-m <模型>`）、`codex_timeout`（单次 Codex 运行最长分钟数，0 = 不限） |
| `/codex-lead:on` / `:off` | 在当前项目开启 / 关闭本流程（默认关闭） |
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

完整路径在开工前要有三份文档，放在 `docs/codex-lead/<功能>/`：需求（每条有可观察的验收标准 AC，由用户确认）、设计、计划（拆阶段、文件归属、依赖、可并行组）。每份都交 `doc-review.sh` 让 Codex 只读审查，P3 定稿后提交到基线分支再开第一个阶段。**做这一步之前先读 `<skill>/references/planning.md`。**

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
   - `tokens=` 是这次运行的 token 用量（审查脚本的摘要里也有），汇报时直接用；`reason=timeout` 表示超过了设置 `codex_timeout`，整棵进程树已被结束，按停工处理。
4. **补充说明**：运行中途想到的要求，不要另写文件了事，一律 `bash <skill>/scripts/addenda.sh add <stage> <文件>`。下一次运行会自动带上（pending → included）。运行结束后逐条核对有没有落实：`addenda.sh confirm <stage> <NN>`，或 `addenda.sh defer <stage> <NN> "<理由>"`。还有 pending / included 的补充说明，阶段不能合入。
5. **停工**：脚本按运行前后的快照和退出码判定 `stalled`（没有改动或非零退出）。处理：用 `templates/resume-stalled.md` 续接一次；仍不动就由主控接手实现（本轮写入者记为 lead），提交信息标「（主控实现）」。有改动但缺交付物的，由主控判断是续接还是接手。
   - **主控接手时记录写入者**：开始前 `snapshot.sh <stage>` 记下起点，改完再快照，然后 `state.sh set <stage> lead_patch '{"from":"<起点>","to":"<终点>"}'`。审查时让 Codex 签核这段差异：起点是本阶段登记过的审查版本时用 `codex-review.sh ... --since <起点>`；否则（脚本会拒绝未登记的起点）做一次完整审查，用 `--focus` 列出主控改过的文件（只列文件，不写结论）。
6. **中断**（对话结束、机器重启）：见 `<skill>/references/recovery.md`。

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
  - 报告默认按固定结构输出（设置 `review_format=json`）：`<sd>/reviews/cr<N>-codex.md` 是渲染好的报告，同名 `.json` 是原始数据；`bash <skill>/scripts/triage-rows.sh <stage> cr<N>` 直接给出 `triage.md` 表格的行，结论和理由由主控核实后填。模型提供方不支持结构化输出时把设置改成 `markdown`。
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

**争议**：状态用脚本登记，正文写在 `triage.md`。合入只看脚本里的状态，只写在 `triage.md` 里的争议拦不住合入。
- **登记**：`bash <skill>/scripts/disputes.sh open <stage> <复核者> "<标题>"`，脚本分配编号 `D-<stage>-NN`（复核者默认是原提出方：`codex`、`claude-1`…）。在 `triage.md` 的同一编号下写原意见与证据、主控理由。
- **分派**：下一轮只把「复核者是它、还没回应过」的 open 争议交给对应的审查方，`disputes.sh list <stage> --assigned <复核者>` 列出的就是这些。Codex 的用 `--triage` 传一份只含这些条目正文的文件；Claude 审查员 i 的写进第 i 个审查员的提示（下一轮 N 变小时，单独为它启动一个只做复核的审查员）。已回应或已关闭的不再传。
- **回应**：复核者回应后 `disputes.sh respond <stage> <编号> agree|disagree`（每条只能回应一次；agree 即关闭）。仍有分歧就交用户裁决，`disputes.sh close <stage> <编号> user-decided "<用户原话>"`；主控改了主意、双方一致时 `disputes.sh close <stage> <编号> agreed`。后续轮次再报同一问题归到原编号；只有新证据或受审内容实质变化才重开。改了别的阶段负责的文件，要那个阶段的主控同意或用户裁决；「合并不冲突」不够。

所有审查方都没有采纳或存疑的意见、且没有 open 的争议，本轮才算通过。记为已知限制的不影响通过。

**第 4 步：返修。** 用 `templates/review.md` 写合并后的意见（现象、要求的语义、要补的测试），只转核实过的结论，不转审查原文；续接写代码的会话。返修后回到第 1 步，用 `--since` 审新增差异。

## 6. P6 合入

合入是独占主仓库的事务：`merge-verify.sh <分支>` 加锁、合并、跑安装 / 类型 / 格式 / 全量测试，`merge-finish.sh commit|abort` 结束并释放锁。本轮审查通过、没有待处理的补充说明和 open 争议才能合入。**合入之前先读 `<skill>/references/merge.md`**（摘要里各个阻断项的处理、首次失败重跑通过的批准、冲突、并行阶段、提交信息）。

## 7. P7 验收

在主干上逐条核对 AC，状态只有：通过 / 失败 / 未验证 / 用户批准延期，每条写版本、环境、证据；交 `doc-review.sh` 审查后由用户确认。**做之前读 `<skill>/references/planning.md` 的「P7 验收」。** 验收后可以运行 `bash <skill>/scripts/snapshot.sh --prune` 清理已合入阶段的快照引用。

## 8. 恢复

清空对话、中断、换机器后，用 `/codex-lead:resume`。状态文件只是索引，要逐个阶段核对 git、运行日志和进程锁，再决定下一步。**恢复之前先读 `<skill>/references/recovery.md`。**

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

## 10. 通用经验

写任务说明、审查、合入时反复踩过的坑（主仓库验证、静默参数、固定结果不许重新生成、反例测试不许削弱、Windows 上的编码和沙箱、并行阶段等）收在 `<skill>/references/lessons.md`。**写第一份任务说明之前、以及每次合入之前读一遍。** 项目专属的经验写进该项目的 project.md。

## 11. 向用户汇报（用用户的语言，简短）

每个阶段合入后说清：
- 做了什么；对应哪些 AC；
- 测试数字（主干总数、本阶段新增；首次失败与重跑的情况）；
- 返修了几轮，各是什么问题；
- 各审查方（Codex、每个 Claude 审查员）各提了几条，采纳、驳回、存疑各几条；有没有主控漏掉、靠审查员才发现的问题；
- 争议项：编号、双方理由、需要用户裁决的单列出来；
- 补充说明：哪些已落实、哪些延期；
- Codex 的 token 用量（写代码和审查分开算：各次运行摘要里的 `tokens=`，或 `state.sh get <stage> runs` 与 `state.sh get <stage> review_tokens`）；
- 下一步。

如实报告：没跑的、跳过的、因环境跳过的、未验证的都要说明；不要把 worktree 里的结果说成主干的结果。
