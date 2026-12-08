#!/usr/bin/env bash
printf 'CL-T17 验证内容变更使缓存失效，重跑批准只在提交时给出\n'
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
assert_contains "$output" 'blocked=0 rerun_approval=required txn=1'
assert_eq $'candidate one\ncandidate one' "$(cat "$TEST_MERGE_READS")"
cl merge-finish abort

printf 'candidate two\n' >"$wt/base.txt"
cl state set rerun reviewed_commit "\"$(cl snapshot rerun)\""
output="$(cl merge-verify codex/rerun)"
assert_contains "$output" 'blocked=0 rerun_approval=required txn=1'

# 改变同一事务的已暂存树：新树要重新验证，带着批准理由也不能提交。
printf 'pending candidate edited\n' >base.txt
git add base.txt
base="$(git rev-parse HEAD)"
if cl merge-finish commit 'edited after verify' codex/rerun --approve-rerun '已核对两次日志'; then
  echo "提交错误接受了验证后改动的内容" >&2
  exit 1
fi
assert_eq "$base" "$(git rev-parse HEAD)"
expect_blocked --resume
assert_contains "$output" 'blocked=1 rerun_approval=required txn=1'
assert_eq $'candidate one\ncandidate one\ncandidate two\npending candidate edited' "$(cat "$TEST_MERGE_READS")"
assert_eq '[]' "$(cl state get rerun rerun_approvals 2>/dev/null || echo '[]')"
cl merge-finish abort
