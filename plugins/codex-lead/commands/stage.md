---
description: 开一个阶段：建 worktree、写任务说明、启动 Codex（有计划时按计划，小改动用 --quick）
argument-hint: '<阶段名> [--quick] [说明]'
---

按 `codex-lead:workflow` skill 的「P4 实现」一节执行（先加载该 skill；写任务说明前读它的 `references/lessons.md`）。参数：`$ARGUMENTS`。

要点：
1. 有 `--quick`：不需要需求、设计、计划文档；主控直接写任务说明，验收标准写进说明里的 Acceptance 表。改动较大时先建议用户走 `/codex-lead:plan`。
2. 没有 `--quick`：阶段名应为 `<功能>-s<N>`，从 `docs/codex-lead/<功能>/plan.md` 找到这个阶段（多个计划都命中或格式不对时问用户），任务说明的范围、依赖、验收标准都照计划写。计划里没有这个阶段就停下来问用户。
3. 完整路径先确认 `docs/codex-lead/<功能>/` 已提交到基线分支（quick 路径跳过这一步）；用 `new-worktree.sh` 建 worktree，用 `brief.sh` 登记任务说明（解析负责的文件），用 `run-codex.sh ... --brief <sd>/brief.md` 在后台启动 Codex。
4. 告诉用户：阶段名、分支、worktree 路径、负责的文件、Codex 已在后台运行。
