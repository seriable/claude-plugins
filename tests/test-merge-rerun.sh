#!/usr/bin/env bash
printf 'CL-T17 验证内容变更使缓存和旧重跑批准失效\n'
. "$(dirname "$0")/lib.sh"
test_repo

export TEST_MERGE_ALTER="$TEST_TMP/should-alter"
export TEST_MERGE_READS="$TEST_TMP/suite-reads"
mkdir -p .claude/codex-lead
cat >.claude/codex-lead/config.env <<'CONFIG'
CL_TEST='cat base.txt >>"$TEST_MERGE_READS"; printf "Tests 1 failed\n"; exit 1'
CL_RERUN='if [ -f "$TEST_MERGE_ALTER" ]; then printf "modified during rerun\n" >base.txt; fi'
CONFIG
git add .claude/codex-lead/config.env
git commit -qm config
test_stage rerun
wt="$CODEX_LEAD_WT_ROOT/rerun"
sd="$TEST_RUNS/rerun"
printf 'candidate one\n' >"$wt/base.txt"
cl state set rerun reviewed_commit "\"$(cl snapshot rerun)\""

expect_blocked() {
  local code=0
  output="$(cl merge-verify "$@" 2>&1)" || code=$?
  [[ "$code" != 0 ]]
  assert_contains "$output" 'blocked=1'
}

touch "$TEST_MERGE_ALTER"
expect_blocked codex/rerun
assert_contains "$output" '已清除缓存检查结果'
assert_eq 'modified during rerun' "$(cat base.txt)"
rm -f -- "$TEST_MERGE_ALTER"
git checkout -- base.txt
output="$(cl merge-verify --resume)"
assert_contains "$output" 'blocked=0 rerun_approval=missing txn=1'
assert_eq $'candidate one\ncandidate one' "$(cat "$TEST_MERGE_READS")"
approval_one="$(printf '%s\n' "$output" | grep '^CL_RERUN: approved ')"
printf '%s\n' "$approval_one" >"$sd/triage.md"
cl merge-finish abort

printf 'candidate two\n' >"$wt/base.txt"
cl state set rerun reviewed_commit "\"$(cl snapshot rerun)\""
output="$(cl merge-verify codex/rerun)"
assert_contains "$output" 'blocked=0 rerun_approval=missing txn=1'
approval_two="$(printf '%s\n' "$output" | grep '^CL_RERUN: approved ')"
[[ "$approval_one" != "$approval_two" ]]
printf '%s\n' "$approval_two" >>"$sd/triage.md"

# 改变同一事务的已暂存树，先前的通过重跑记录也不能审批新树。
printf 'pending candidate edited\n' >base.txt
git add base.txt
expect_blocked --resume
assert_contains "$output" 'blocked=1 rerun_approval=missing txn=1'
approval_three="$(printf '%s\n' "$output" | grep '^CL_RERUN: approved ')"
[[ "$approval_two" != "$approval_three" ]]
assert_eq $'candidate one\ncandidate one\ncandidate two\npending candidate edited' "$(cat "$TEST_MERGE_READS")"
cl merge-finish abort
