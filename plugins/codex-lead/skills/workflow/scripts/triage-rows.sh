#!/usr/bin/env bash
# 把一轮 Codex 结构化审查报告转成 triage.md 表格的行（结论和理由留空，由主控核实后填写）。
# 用法：triage-rows.sh <stage> <cr编号，例如 cr1>
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"
[[ "$#" = 2 && "$2" =~ ^cr[0-9]+$ ]] || { echo "用法：triage-rows.sh <stage> <cr编号，例如 cr1>" >&2; exit 1; }
cl_stage_name "$1"
report="$CL_RUNS/$1/reviews/$2-codex.json"
[[ -f "$report" ]] || { echo "没有结构化报告：$report（审查不是 json 格式，或这一轮还没审）" >&2; exit 1; }
cl_py "$(cl_native_path "$(dirname "$0")/review-render.py")" rows "$(cl_native_path "$report")" "$2-codex"
