#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

[[ "$#" = 1 ]] || { echo "用法：owns-check.sh <stage>" >&2; exit 1; }
stage="$1"
stored="$(cl_state_get "$stage" worktree)"
wt="$(cl_py -c 'import json, sys; sys.stdout.reconfigure(newline="\n"); print(json.loads(sys.argv[1]))' "$stored")"
[[ -n "$wt" ]] || { echo "阶段没有工作树：$stage" >&2; exit 1; }
snapshot="$(bash "$CL_SKILL_DIR/scripts/snapshot.sh" --worktree "$wt")"
result="$(cl_state_op owns-check "$stage" "$snapshot" "$CL_BASE_BRANCH"
)"
if [[ "$result" = *$'\n'* ]]; then
  echo "越界文件："
  printf '%s\n' "${result%$'\n'*}"
fi
cl_summary "stage=$stage" "out_of_scope=${result##*$'\n'}"
