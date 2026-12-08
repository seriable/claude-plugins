# 恢复

本文是 `codex-lead:workflow` 的一部分；`<skill>`、`<runs>`、`<sd>` 的含义见 SKILL.md。

清空对话、中断、换机器后，用 `/codex-lead:resume` 或按下面做：
1. `bash <skill>/scripts/state.sh list` 看索引（旧的平铺 `_runs/<stage>.*` 显示为 legacy）。
2. 逐个核对真实状态：worktree 的 git 状态；是否已合入（state 的 phase 是 merged 或 accepted，且 `merge-finish.sh` 记录的合入提交 `merged_commit` 是基线分支的祖先；索引说已合入但核对不上的，按未合入处理并修正索引；不要用 `git branch --merged`，刚切出的空分支也会被它当成已合入）；`<sd>/logs/` 里最近一次运行的 exit 和 last；记录的包装进程 pid（这是 Windows 原生 pid，用 `bash <skill>/scripts/lock.sh _alive <pid>` 查：0 在，1 不在，2 无法确认；不要用 `kill -0`）和阶段的 Codex 进程锁（锁名是 `state.sh get <stage> runs` 里最后一次运行的 `process_lock`，用 `lock.sh status <锁名>` 看 `alive=`；锁已不存在等同于 false）——任一为 true，当作仍在运行；都为 false 就是运行中断。`alive=unknown` 且日志不再增长、任务管理器里也没有对应的 codex 进程时，告诉用户核对结果，经同意后 `lock.sh clear <锁名> --force` 清掉过期锁。合入事务锁（`merge-*`）显示 `alive=n/a persistent=1`，不看 alive，用 `merge-verify.sh --resume <分支>` 或 `merge-finish.sh abort <分支>` 处理。与索引不一致时以核对结果为准，用 `state.sh set` 修正。
3. 下一步：还在运行 → 只挂监视（一个等待 last 文件出现或日志停止更新的后台命令）；运行中断 → 用 `templates/resume-interrupted.md` 续接原会话（会话 ID 用 `bash <skill>/scripts/state.sh get <stage> runs` 取：它会在包装进程被结束、`.session` 缺失时从 `<sd>/logs/<run>.log` 的 `session id:` 行补记）；拿不到原会话 → 用 `<sd>/brief.md` 加当前 diff 开新会话；stalled → SKILL.md 第 4 节第 5 条；有补充说明待处理 → SKILL.md 第 4 节第 4 条；待审查 → SKILL.md 第 5 节；合入事务中断 → `merge-verify.sh --resume <本阶段分支>`。
   - 还要看前段：`docs/codex-lead/*/` 里状态不是「用户已确认」「主控定稿」的文档，以及 `<runs>/docs/` 里只有 prompt 没有报告的文档审查，一并列出。
4. 动手前先用一张表告诉用户核对结果和下一步；合入、真实付费调用先等用户同意。
5. 跨机器恢复需要把 worktree 和 `<runs>` 一起迁移。
