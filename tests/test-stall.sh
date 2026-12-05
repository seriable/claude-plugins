#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T04 停工检测与运行快照\n'
test_repo
test_stage stage
printf '# 任务\n' >"$TEST_TMP/说明.md"
cl brief stage "$TEST_TMP/说明.md"

code=0
output="$(cl run-codex stage stage)" || code=$?
assert_eq 1 "$code"
assert_contains "$output" 'exit=0 session=12345678-1234-1234-1234-123456789abc changed=0 addenda_included=0'
assert_eq '"stalled"' "$(cl state get stage phase)"
assert_eq '"no-change"' "$(cl state get stage stall_reason)"
before="$TEST_RUNS/stage/logs/stage-r1"
assert_eq "$(cat "$before.pre")" "$(cat "$before.post")"
assert_eq 0 "$(cat "$before.exit")"

export TEST_FAKE_CODEX_EXIT=7 TEST_FAKE_CODEX_BODY='printf "edit\n" >>base.txt'
code=0
output="$(cl run-codex stage stage)" || code=$?
assert_eq 7 "$code"
assert_contains "$output" 'exit=7 session=12345678-1234-1234-1234-123456789abc changed=1'
assert_eq '"stalled"' "$(cl state get stage phase)"
assert_eq '"exit-7"' "$(cl state get stage stall_reason)"
after="$TEST_RUNS/stage/logs/stage-r2"
if [[ "$(cat "$after.pre")" = "$(cat "$after.post")" ]]; then
  printf '运行修改未进入后置快照\n' >&2
  exit 1
fi
assert_eq 7 "$(cat "$after.exit")"
assert_eq 2 "$(cl state get stage round)"
