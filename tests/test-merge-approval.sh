#!/usr/bin/env bash
printf 'CL-T18 首次全量通过和重跑仍失败均无需重跑审批\n'
. "$(dirname "$0")/lib.sh"
test_repo

mkdir -p .claude/codex-lead
cat >.claude/codex-lead/config.env <<'CONFIG'
CL_TEST='if [ -f fail.txt ]; then printf "Tests 2 failed\n"; exit 1; fi'
CL_RERUN='printf "Tests 1 failed\n"; exit 1'
CONFIG
git add .claude/codex-lead/config.env
git commit -qm config
test_stage approval
wt="$CODEX_LEAD_WT_ROOT/approval"
printf 'ready\n' >"$wt/base.txt"
cl state set approval reviewed_commit "\"$(cl snapshot approval)\""
output="$(cl merge-verify codex/approval)"
assert_contains "$output" 'first_failures=0 rerun_failures=skipped'
assert_contains "$output" 'blocked=0 rerun_approval=none txn=1'
cl merge-finish abort codex/approval

touch "$wt/fail.txt"
cl state set approval reviewed_commit "\"$(cl snapshot approval)\""
code=0
output="$(cl merge-verify codex/approval)" || code=$?
[[ "$code" != 0 ]]
assert_contains "$output" 'first_failures=2 rerun_failures=1'
assert_contains "$output" 'blocked=1 rerun_approval=none txn=1'
cl merge-finish abort codex/approval
