#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T21 无会话启动失败后重送补充说明\n'
test_repo
test_stage stage
brief="$TEST_TMP/说明.md"
printf '# 任务\n' >"$brief"
cl brief stage "$brief"
printf '启动失败后仍要带上\n' >"$brief"
cl addenda add stage "$brief"

export TEST_FAKE_CODEX_START_EXIT=3
code=0
output="$(cl run-codex stage stage)" || code=$?
assert_eq 3 "$code"
assert_contains "$output" 'exit=3 session= changed=0 addenda_included=1'
assert_contains "$(cl state get stage runs)" '"session": ""'
assert_eq '{"01": "included"}' "$(cl state get stage addenda)"

export TEST_FAKE_CODEX_START_EXIT=0 TEST_FAKE_CODEX_BODY='printf "changed\n" >base.txt'
assert_contains "$(cl run-codex stage stage)" 'changed=1 addenda_included=1'
assert_contains "$(cat "$TEST_FAKE_CODEX_CAPTURE")" $'## Addendum 01\n\n启动失败后仍要带上'
cl addenda confirm stage 01
assert_eq '{"01": "confirmed"}' "$(cl state get stage addenda)"
