# P6 合入（独占主仓库的事务）

本文是 `codex-lead:workflow` 的一部分；`<skill>`、`<runs>`、`<sd>` 的含义见 SKILL.md。

```sh
bash <skill>/scripts/merge-verify.sh [--wait <秒>] codex/<stage-slug>   # 加锁 → wip 提交 → merge --no-commit → 安装 / 类型 / 格式 / 全量测试
bash <skill>/scripts/merge-finish.sh commit "<提交信息>" codex/<stage-slug> [--approve-rerun "<证据和决定>"]   # 或 merge-finish.sh abort codex/<stage-slug>；两者都释放锁
bash <skill>/scripts/merge-verify.sh --resume codex/<stage-slug>        # 事务中断后继续
```

- **合入前先自查**（不加锁）：没有 pending / included 的补充说明（`addenda.sh list`），没有 open 争议（`disputes.sh list <stage>`），本轮审查已通过。计划定了「合入指标」的，还要在待合入的版本上跑完整评测，把结果和基线对比写进 `triage.md`；没达到合入条件就不合入，回到返修或告诉用户。
- 锁从 `merge-verify.sh` 开始一直持有到 `merge-finish.sh`；其他阶段的合入和全量测试会排队。`--resume`、`commit`、`abort` **一律带上本阶段的分支名**：脚本会拒绝操作别的阶段的事务。遇到「另一个阶段的合入事务正在进行」时，不要去 resume 或 abort 它，用 `--wait <秒>` 排队，或等它结束。**摘要出现阻断项（`needs_delta_review=1`、`blocked=1`）或重跑后仍失败（`rerun_failures>0`；没配 `CL_RERUN` 时看 `first_failures>0`）时，先 `merge-finish.sh abort <本阶段分支>` 释放锁、退出合并状态**，处理完再重新 `merge-verify.sh`；不要占着锁去返修或补审。摘要里 `txn=0` 表示预检就被拦下、没有开始事务，这时不需要 abort，直接处理阻断项。唯一的例外：`rerun_approval=required`（首次失败、`CL_RERUN` 重跑通过，只差主控的批准）且没有其他阻断项时，保留事务，主控核对验证日志里首次和重跑两份结果，提交时用 `--approve-rerun "<证据和决定>"` 写明为什么可以接受。理由会记进验证日志和阶段索引（`rerun_approvals`）；批准只对这一次提交有效，验证后内容再变要重新验证。
- 全量测试只保留首次结果；配置了 `CL_RERUN` 时自动重跑一次，摘要给出 `first_failures` 和 `rerun_failures`。**首次失败而重跑通过的，不带 `--approve-rerun` 不能提交**；不要把单个文件单独重跑通过当作通过。
- 摘要里的阻断项必须先处理：
  - `needs_delta_review`：阶段自己的待合入内容和 `reviewed_commit` 不同（审查后又改过）。处理：`merge-finish.sh abort` → 按 SKILL.md 第 5 节用 `--since <reviewed_commit>` 补审新增差异 → 重新 `merge-verify.sh`。
  - `merge_differs=1`：合并结果和受审内容不同，因为主干前进了。这只是提示，不阻断；主控判断别的阶段的改动是否影响本阶段的结论（全量测试已在合并结果上跑过）。
  - 冲突解决：合并时有冲突、由人解决的文件，这些内容没人审过，脚本会列出并阻断。处理：abort → 把主干合进阶段分支并解决冲突 → 补审冲突解决的部分 → 重新 `merge-verify.sh`。
  - `blocked`：真正的阻断项——未处理的补充说明、open 争议、冲突、重跑后仍失败、主工作区不干净（注意主仓库里未提交的 `docs/codex-lead/` 草稿也会挡住合入，先提交）。待批准的重跑不算在内，看 `rerun_approval`。
  - **提交钩子**：合入时的 wip 提交会触发项目的 pre-commit 钩子。格式化类钩子会改写受审内容，导致 `needs_delta_review=1`；钩子失败则合入中止。审查前先在 worktree 里跑一遍钩子（或先提交一次），可以避免多一轮补审。
- **并行阶段**：一个阶段合入后，其余阶段先把主干合进自己的分支（记录 `verified_main`），主控判断哪些审查结论需要更新，在合并后的代码上重新跑全量。
- 提交信息：`feat(<模块>): <阶段> <要点>（Codex 实现，主控审查；N 测试通过）`；主控接手的标「主控实现」；项目有规范时按 project.md；末尾加对话要求的署名行。
