---
description: 需求 → 设计 → 计划（P1–P3）：主控写文档，Codex 只读审查，需求经用户确认后才往下走
argument-hint: '<功能名> [需求描述]'
---

先加载 `codex-lead:workflow` skill，再读它的 `references/planning.md`，按「P1–P3 需求、设计、计划」一节执行。参数：`$ARGUMENTS`（第一个词是功能名，其余是用户对需求的描述）。

要点：
1. 读 `.claude/codex-lead/project.md`；没有就先提示用户运行 `/codex-lead:init`。
2. P1：和用户澄清需求，用 `templates/requirements.md` 写 `docs/codex-lead/<功能名>/requirements.md`；交 `doc-review.sh` 审查，核实意见后改文档；把需求摘要和「待用户决定」交给用户。**用户确认前停在这里，不进入 P2。**
3. 用户确认后：P2 设计、P3 计划，每份都交 `doc-review.sh` 审查并记录处理结论；关键决策和争议交用户。
4. 结束时告诉用户：各阶段的划分、可并行组、下一步用 `/codex-lead:stage <阶段>` 开工。
