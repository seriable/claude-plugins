#!/usr/bin/env bash
# 用法：bash tests/run.sh [test-名字.sh ...]
# 并行数由 CL_TEST_JOBS 决定（默认 4；设为 1 即串行）。每个测试用自己的临时项目，互不影响。
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
shopt -s nullglob
if [ "$#" -gt 0 ]; then
  tests=()
  for name in "$@"; do tests+=("$here/${name##*/}"); done
else
  tests=("$here"/test-*.sh)
fi
if [ -z "${tests[0]:-}" ]; then
  echo "找不到测试" >&2
  echo "passed=0 failed=1"
  exit 1
fi

jobs="${CL_TEST_JOBS:-4}"
results="$(mktemp -d "${TMPDIR:-/tmp}/codex-lead-results.XXXXXXXX")"
trap 'rm -rf -- "$results"' EXIT

# 每个测试的输出先写进自己的文件，结束后整段打印，并行时不会交错。
printf '%s\0' "${tests[@]}" | RESULTS="$results" xargs -0 -n 1 -P "$jobs" bash -c '
  name="${1##*/}"
  start=$SECONDS
  if bash "$1" >"$RESULTS/$name.log" 2>&1; then status=pass; else status=fail; fi
  printf "%s\n" "$status" >"$RESULTS/$name.status"
  {
    cat "$RESULTS/$name.log"
    if [ "$status" = fail ]; then printf "失败：%s\n" "$name"; fi
    printf "[%s] %s（%s 秒）\n" "$status" "$name" "$((SECONDS - start))"
  } | cat
' _

passed=0
failed=0
for test_file in "${tests[@]}"; do
  if [ "$(cat "$results/${test_file##*/}.status" 2>/dev/null)" = pass ]; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
  fi
done
printf 'passed=%s failed=%s\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
