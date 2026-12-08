#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

[[ "$#" = 2 ]] || { echo "用法：brief.sh <stage> <file>" >&2; exit 1; }
stage="$1"
source_file="$(cl_native_path "$2")"

count="$(cl_state_op brief "$stage" "$source_file"
)"
echo "已保存阶段 $stage 的任务说明"
cl_summary "stage=$stage" "owns=$count"
