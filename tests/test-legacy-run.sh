#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T06 旧布局运行与状态列表兼容\n'
test_repo
legacy="$CODEX_LEAD_WT_ROOT/旧 工作树"
mkdir -p "$TEST_RUNS"
git worktree add -q -b codex/old "$legacy" main
printf '# 旧说明\n' >"$TEST_RUNS/old.md"
export TEST_FAKE_CODEX_BODY='printf "changed\n" >base.txt'
assert_contains "$(cl run-codex old "$(cl_native_path "$legacy")")" 'exit=0 session=12345678-1234-1234-1234-123456789abc changed=1'
assert_eq '12345678-1234-1234-1234-123456789abc' "$(cat "$TEST_RUNS/old.session")"
assert_eq 'fake codex result' "$(cat "$TEST_RUNS/old-last.txt")"
assert_contains "$(cl state list)" $'old\tlegacy'
[[ ! -e "$TEST_RUNS/old/state.json" ]]
