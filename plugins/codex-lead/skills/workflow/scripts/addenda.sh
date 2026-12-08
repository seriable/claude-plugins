#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

action="${1:-}"
case "$action" in
  add|confirm) [[ "$#" = 3 ]] ;;
  list) [[ "$#" = 2 ]] ;;
  defer) [[ "$#" = 4 ]] ;;
  *) false ;;
esac || { echo "用法：addenda.sh add <stage> <file> | list <stage> | confirm <stage> <NN> | defer <stage> <NN> <理由>" >&2; exit 1; }
stage="$2"
cl_stage_name "$stage"

if [[ "$action" = list ]]; then
  additions="$(cl_state_get "$stage" addenda)"
  count="$(cl_py -c 'import json, sys; sys.stdout.reconfigure(newline="\n"); print(len(json.loads(sys.argv[1])))' "$additions")"
  cl_py -c 'import json, sys
sys.stdout.reconfigure(newline="\n")
for number, status in sorted(json.loads(sys.argv[1]).items(), key=lambda pair: int(pair[0])):
    print(f"{number}\t{status}")
' "$additions"
  cl_summary "stage=$stage" "addenda=$count"
  exit 0
fi

value="$3"
[[ "$action" != add ]] || value="$(cl_native_path "$value")"
result="$(cl_state_op addenda "$stage" "$action" "$value" "${4:-}"
)"
read -r number status <<<"$result"
echo "已更新阶段 $stage 的补充说明 $number"
cl_summary "stage=$stage" "addendum=$number" "status=$status"
