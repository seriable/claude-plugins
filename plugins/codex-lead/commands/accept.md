---
description: 验收（P7）：逐条记录验收标准的状态和证据，Codex 审核结论，用户确认
argument-hint: '<功能名或阶段名>'
---

先加载 `codex-lead:workflow` skill，再读它的 `references/planning.md` 里「P7 验收」一节，按那一节执行。参数：`$ARGUMENTS`。

要点：
1. 找到验收标准：功能用 `docs/codex-lead/<功能名>/requirements.md`，结果写 `docs/codex-lead/<功能名>/acceptance.md`（`templates/acceptance.md`）；quick 阶段直接填 `<runs>/<阶段>/brief.md` 末尾的 Acceptance 表，不另建文件。
2. 在主干上逐条核对，写结果：通过、失败、未验证、用户批准延期；每条写版本、环境、证据。没有证据不能写通过。
3. 需要真实运行（付费模型、设备）的，按 project.md 里用户批准的范围执行；超出范围先问用户，没验的保留「未验证」。
4. 交 `doc-review.sh <名称>-acc acceptance <验收文件或 brief.md>` 审查，核实后改文档，再交用户确认。失败的条目回到修复，保留原编号。
