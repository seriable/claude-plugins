# P1–P3 需求、设计、计划，P7 验收

本文是 `codex-lead:workflow` 的一部分；`<skill>`、`<runs>`、`<sd>` 的含义见 SKILL.md。

## P1–P3 需求、设计、计划

文档放在 `docs/codex-lead/<功能>/`，随仓库提交（项目另有文档位置时按 project.md）。

**P1 需求**
1. 和用户澄清：目标、使用场景、规则、范围、不做什么。用户说的规则原样记下，标 `user` 并附原话；主控补全的标 `ai`，作为建议。
2. 用 `templates/requirements.md` 写文档。每条需求都有可观察的验收标准 AC。
3. 交 Codex 只读审查：`bash <skill>/scripts/doc-review.sh <功能>-req-cr1 requirements <文档> [--related "<路径>"]`（后台运行）。
4. 核实意见（同 SKILL.md 第 5 节第 3 步），改文档，处理记录写进 `<runs>/docs/<功能>-triage.md`。
5. 把需求摘要、AI 补的建议、「待用户决定」交给用户。**用户确认前不进入 P2。** 文档里写明确认日期。

**P2 设计**：用 `templates/design.md`，每节标明覆盖的 R；交 `doc-review.sh ... design`；关键决策和争议交用户。

**P3 计划**：用 `templates/plan.md` 拆阶段，写清每个阶段负责的文件、依赖、可并行组、覆盖的 AC、测试前缀；交 `doc-review.sh ... plan`，重点查同组归属重叠和依赖顺序。

审查文档时也遵守 SKILL.md 第 5 节的争议规则（文档争议只记在这份 triage 里，不用 `disputes.sh`）：第二轮起用 `--disputes <文件>`，文件里**只放复核者是 Codex、还没回应过的 open 争议**（编号 `D-<功能>-<req|design|plan|acc>-NN`，记在 `<runs>/docs/<功能>-triage.md`）。

**提交文档**：P3 定稿后、开第一个阶段之前，把 `docs/codex-lead/<功能>/` 提交到基线分支（worktree 从基线分支切出，没提交的文档 Codex 看不到）。P7 用户确认后同样提交 `acceptance.md`。任务说明里用 worktree 内的路径引用 requirements.md（AC 的正文在那里）。

## P7 验收

完整路径用 `templates/acceptance.md`，写 `docs/codex-lead/<功能>/acceptance.md`；quick 路径直接填 `<sd>/brief.md` 末尾的 Acceptance 表（状态、证据、版本、环境几列），审查时把这个文件交给 `doc-review.sh ... acceptance`。在主干上逐条核对 AC：
- 状态只有四种：**通过 / 失败 / 未验证 / 用户批准延期**；每条写版本（提交号）、环境、证据。没有证据不能写通过；只有离线证据的写明只覆盖离线。
- 需要真实运行的（付费模型、设备），按 project.md 里用户批准的范围执行；超出范围先报预计用量等用户同意；没验的保留「未验证」。
- 交 `doc-review.sh <名称>-acc acceptance <文件>` 审查，核实后交用户确认。
- 失败的 AC 回到 P4 修复，保留原编号；只有用户决定改变范围时才改需求。
