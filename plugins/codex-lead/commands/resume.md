---
description: 从断点继续一个或全部阶段（清空对话、中断、换机器之后）
argument-hint: '[阶段名]'
---

先加载 `codex-lead:workflow` skill，再读它的 `references/recovery.md`，按其中的步骤执行。参数：`$ARGUMENTS`（为空表示检查全部阶段）。

要点：
1. `state.sh list` 只是索引；逐个阶段用 git（worktree 改动、分支是否已合入）、运行记录（logs/、last、exit）和进程状态（包装进程 pid 用 `lock.sh _alive <pid>` 查，阶段 Codex 进程锁用 `state.sh get <stage> runs` 里最后一次运行的 `process_lock` 执行 `lock.sh status <锁名>`（锁不存在等同于 false；unknown 按 `references/recovery.md` 第 2 步核对）；任一为 true 都当作仍在运行）核对真实状态，两者不一致时以核对结果为准，并用 `state.sh set` 修正。
2. 按核对出的状态决定下一步：还在运行就只挂监视；运行中断就用 `templates/resume-interrupted.md` 续接原会话（会话 ID 用 `state.sh get <stage> runs` 取）；停工就按停工规则处理；有未交付或未确认的补充说明先处理；待审查就启动审查；合入事务中断就 `merge-verify.sh --resume <本阶段分支>`（只续做本阶段的事务；别的阶段的事务不要动）。
3. 还要列出进行中的前段工作：`docs/codex-lead/*/` 里没有被确认或定稿的文档、`<runs>/docs/` 里没有报告的文档审查。
4. 开始做之前，先用一张简短的表告诉用户每个阶段的核对结果和你要做的下一步；涉及合入或真实付费调用的，先等用户同意。
