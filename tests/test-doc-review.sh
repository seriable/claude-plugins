#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T22 文档审查摘要字段和路径转义\n'
test_repo
doc="$TEST_TMP/需求.md"
name='需求 50%'
printf '# 需求\n' >"$doc"
output="$(cl doc-review "$name" requirements "$doc")"
summary="${output##*$'\n'}"
expected="$TEST_RUNS/docs/$name.md"
[[ -s "$expected" ]]
assert_contains "$summary" '50%25.md'
assert_contains "$summary" '需求%2050'
MSYS2_ARG_CONV_EXCL='*' cl_py -c '
from urllib.parse import unquote
import sys

summary, expected = sys.argv[1:]
values = dict(token.split("=", 1) for token in summary.split(" "))
assert values["exit"] == "0" and values["kind"] == "requirements", values
assert values["guard"] == "read-only-ok", values
assert unquote(values["out"], errors="strict") == expected, values
' "$summary" "$expected"
prompt_file="$TEST_RUNS/docs/$name.prompt.md"
prompt="$(cat "$prompt_file")"
assert_contains "$prompt" '[trigger: observed | reachable]'
assert_contains "$prompt" '### Known limitations'
