#!/usr/bin/env bash
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
shopt -s nullglob
tests=("$here"/test-*.sh)
passed=0
failed=0
if [ -z "${tests[0]:-}" ]; then
  echo "找不到测试" >&2
  failed=1
fi
for test_file in ${tests[@]+"${tests[@]}"}; do
  if bash "$test_file"; then
    passed=$((passed + 1))
  else
    printf '失败：%s\n' "${test_file##*/}" >&2
    failed=$((failed + 1))
  fi
done
printf 'passed=%s failed=%s\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
