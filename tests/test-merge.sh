#!/usr/bin/env bash
printf 'CL-T11 合入事务提交、撤销、续做和全量重跑\n'
. "$(dirname "$0")/lib.sh"
test_repo

export TEST_SUITE_MARKERS="$TEST_TMP/首次重跑记录"
mkdir -p .claude/codex-lead
cat >.claude/codex-lead/config.env <<'CONFIG'
CL_TEST='echo first >>"$TEST_SUITE_MARKERS"; printf "Tests 3 failed | 2 passed\n"; exit 1'
CL_RERUN='echo rerun >>"$TEST_SUITE_MARKERS"'
CONFIG
git add .claude/codex-lead/config.env
git commit -qm config
main="$(git rev-parse HEAD)"
test_stage first
wt="$CODEX_LEAD_WT_ROOT/first"
printf 'change\n' >"$wt/base.txt"
snapshot="$(cl snapshot first)"
cl state set first reviewed_commit "\"$snapshot\""
sd="$TEST_RUNS/first"

require_failure() {
  status=0
  output="$("$@" 2>&1)" || status=$?
  if [[ "$status" = 0 ]]; then printf '命令意外成功：%s\n%s\n' "$*" "$output" >&2; exit 1; fi
}

for state in pending included; do
  cl state set first addenda "{\"01\":\"$state\"}"
  require_failure cl merge-verify codex/first
  assert_contains "$output" 'blocked=1'
  assert_contains "$output" 'rerun_approval=none txn=0'
  assert_eq "$main" "$(git rev-parse HEAD)"
  assert_contains "$(cl lock status)" 'locks=0'
done
cl state set first addenda '{"01":"confirmed"}'
assert_contains "$(cl disputes open first codex '重试 次数')" 'dispute=D-first-01 status=open'
require_failure cl merge-verify codex/first
assert_contains "$output" 'open'
assert_contains "$output" 'rerun_approval=none txn=0'
assert_contains "$(cl disputes list first --assigned codex)" $'D-first-01\topen\tcodex\t-\t重试 次数'
assert_contains "$(cl disputes respond first D-first-01 disagree)" 'status=open'
require_failure cl disputes respond first 1 agree
assert_contains "$output" '已经回应过'
assert_contains "$(cl disputes list first --assigned codex)" 'disputes=0 open=1'
require_failure cl disputes close first 01 user-decided
assert_contains "$(cl disputes close first 01 user-decided '用户：按主控的办')" 'status=user-decided'

printf 'keep main dirty\n' >dirty.txt
require_failure cl merge-verify codex/first
assert_contains "$output" '主工作区有未完成的合并或未提交的改动'
assert_contains "$output" 'blocked=1 rerun_approval=none txn=0'
rm -f -- dirty.txt

output="$(cl merge-verify codex/first)"
assert_contains "$output" 'first_failures=3 rerun_failures=0 needs_delta_review=0 merge_differs=0 blocked=0 rerun_approval=required txn=1'
assert_contains "$output" '--approve-rerun'
assert_eq "$main" "$(git rev-parse HEAD)"
assert_contains "$(cl lock status)" 'locks=1'
assert_eq '"merging"' "$(cl state get first phase)"
require_failure cl merge-verify codex/first
assert_contains "$output" '当前合入事务由分支 codex/first（阶段 first）持有'
assert_contains "$output" 'blocked=1 rerun_approval=none txn=1'
require_failure cl merge-finish commit 'before recorded approval'
assert_contains "$output" '--approve-rerun'
require_failure cl merge-finish commit 'blank approval' codex/first --approve-rerun ' '
assert_eq "$main" "$(git rev-parse HEAD)"
assert_eq $'first\nrerun' "$(cat "$TEST_SUITE_MARKERS")"
# 验证后提交前到达的补充说明仍阻止收尾。
printf 'late requirements\n' >"$TEST_TMP/late.md"
cl addenda add first "$TEST_TMP/late.md"
require_failure cl merge-finish commit 'must stay pending'
assert_contains "$output" 'pending'
assert_contains "$(cl lock status)" 'locks=1'
cl state set first addenda '{"01":"confirmed","02":"confirmed"}'
cl merge-finish commit 'first integrated' --approve-rerun '首次 3 个失败是已知的偶发超时，重跑全过'
assert_contains "$(cl state get first rerun_approvals)" '首次 3 个失败是已知的偶发超时，重跑全过'
assert_contains "$(cat "$TEST_RUNS/merge-codex-first.log")" '重跑批准 tree='
assert_eq '"merged"' "$(cl state get first phase)"
assert_eq "\"$main\"" "$(cl state get first verified_main)"
merged="$(cl state get first merged_commit | tr -d '"')"
assert_eq "$(git rev-parse HEAD)" "$merged"
git merge-base --is-ancestor "$merged" main
assert_contains "$(cl lock status)" 'locks=0'
assert_eq 'change' "$(cat base.txt)"

# 即使现场冲突已处理，原阶段的审查仍未覆盖冲突解决。
test_stage conflict
wt="$CODEX_LEAD_WT_ROOT/conflict"
printf 'source\n' >"$wt/base.txt"
snapshot="$(cl snapshot conflict)"
cl state set conflict reviewed_commit "\"$snapshot\""
printf 'main\n' >base.txt
git add base.txt
git commit -qm diverged
main="$(git rev-parse HEAD)"
require_failure cl merge-verify codex/conflict
assert_contains "$output" '合并未完成'
assert_contains "$output" 'merge-finish.sh abort codex/conflict'
assert_contains "$output" '在阶段分支合入基线 main，解决冲突并完成审查'
assert_contains "$output" 'blocked=1 rerun_approval=none txn=1'
assert_contains "$(cl lock status)" 'locks=1'
require_failure cl merge-verify --resume codex/conflict
assert_contains "$output" 'merge-finish.sh abort codex/conflict'
assert_contains "$output" 'blocked=1 rerun_approval=none txn=1'
git checkout --ours -- base.txt
git add base.txt
require_failure cl merge-verify --resume
assert_contains "$output" '缺少原始自动合并树'
assert_contains "$output" 'merge-finish.sh abort codex/conflict'
assert_contains "$output" 'blocked=1 rerun_approval=none txn=1'
require_failure cl merge-finish commit 'ours is still an unreviewed conflict resolution'
assert_contains "$output" '缺少原始自动合并树'
assert_contains "$(cl lock status)" 'locks=1'
assert_contains "$(cl lock status)" 'locks=1'
cl merge-finish abort
assert_eq "$main" "$(git rev-parse HEAD)"
assert_eq 'main' "$(cat base.txt)"
assert_eq '"drafted"' "$(cl state get conflict phase)"
assert_contains "$(cl lock status)" 'locks=0'
