#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T03 补充说明状态流转与提示拼接\n'
test_repo
test_stage stage
brief="$TEST_TMP/中文 任务.md"
printf '# 原始任务\n' >"$brief"
cl brief stage "$brief"
first="$TEST_TMP/补充 一.md"
second="$TEST_TMP/补充 二.md"
printf '第一条补充\n' >"$first"
printf '第二条补充\n' >"$second"
assert_contains "$(cl addenda add stage "$first")" 'addendum=01 status=pending'
assert_contains "$(cl addenda add stage "$second")" 'addendum=02 status=pending'
assert_contains "$(cl addenda list stage)" $'01\tpending\n02\tpending'
code=0
unknown="$(cl addenda confirm stage 99 2>&1)" || code=$?
assert_eq 1 "$code"
assert_contains "$unknown" '未知补充说明编号 99，已有编号：01、02'
if cl addenda confirm stage 01; then
  printf '待纳入的补充说明被错误确认\n' >&2
  exit 1
fi

export TEST_FAKE_CODEX_BODY='printf "edited\n" >base.txt'
assert_contains "$(cl run-codex stage stage)" 'changed=1 addenda_included=2'
assert_contains "$(cat "$TEST_FAKE_CODEX_CAPTURE")" $'# 原始任务\n\n## Addendum 01\n\n第一条补充\n\n## Addendum 02\n\n第二条补充'
assert_contains "$(cl addenda list stage)" $'01\tincluded\n02\tincluded'
assert_contains "$(cl state get stage runs)" '"addenda": ["01", "02"]'
cl addenda confirm stage 1
if cl addenda defer stage 02 ' '; then
  printf '空白理由被错误接受\n' >&2
  exit 1
fi
cl addenda defer stage 2 '延期：等待后续阶段'
assert_contains "$(cl addenda list stage)" $'01\tconfirmed\n02\tdeferred'
assert_eq '延期：等待后续阶段' "$(cat "$TEST_RUNS/stage/addenda/02.reason.md")"

export TEST_FAKE_CODEX_BODY='printf "edited again\n" >base.txt'
assert_contains "$(cl run-codex stage-r1 stage --resume 'abcdef01-2345-6789-abcd-ef0123456789')" 'changed=1 addenda_included=0'
if [[ "$(cat "$TEST_FAKE_CODEX_CAPTURE")" = *'条补充'* ]]; then
  printf '已处理的补充说明被再次纳入\n' >&2
  exit 1
fi
