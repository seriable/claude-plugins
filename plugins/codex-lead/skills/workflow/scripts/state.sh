#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

action="${1:-}"
case "$action" in
  get|_get) [[ "$#" = 2 || "$#" = 3 ]] ;;
  set) [[ "$#" = 4 ]] ;;
  list) [[ "$#" = 1 ]] ;;
  _op) [[ "$#" -ge 3 ]] ;;
  _resolve) [[ "$#" = 3 ]] ;;
  *) false ;;
esac || { echo "用法：state.sh get <stage> [key] | set <stage> <key> <JSON> | list" >&2; exit 1; }

# _op <名称> <stage> [参数...]：在阶段锁内执行 ops/<名称>.py 这个事务。
op=
if [[ "$action" = _op ]]; then op="$2"; stage="$3"; shift 3
else
  stage="${2:-}"
  if [[ "$#" -gt 1 ]]; then shift 2; else shift; fi
fi
[[ "$action" = list ]] || cl_stage_name "$stage"

MSYS2_ARG_CONV_EXCL='*' cl_py "$(cl_native_path "$(dirname "$0")/state.py")" \
  "$action" "$(cl_native_path "$CL_RUNS")" "$stage" "$op" "$@"

case "$action" in
  get) cl_summary "stage=$stage" "read=1" >&2 ;;
  set) cl_summary "stage=$stage" "updated=1" ;;
esac
