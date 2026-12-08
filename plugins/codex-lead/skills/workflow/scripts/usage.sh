#!/usr/bin/env bash
# Codex token 用量汇总：按阶段列出写代码和审查的用量，按功能小计；文档审查按日志统计。
# 用法：usage.sh [<功能或阶段>]
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"
[[ "$#" -le 1 ]] || { echo "用法：usage.sh [<功能或阶段>]" >&2; exit 1; }

MSYS2_ARG_CONV_EXCL='*' cl_py - "$(cl_native_path "$CL_RUNS")" "${1:-}" <<'PY'
import json
from pathlib import Path
import re
import sys

sys.stdout.reconfigure(newline="\n")
root, only = Path(sys.argv[1]), sys.argv[2]


def log_tokens(path):
    # 与 lib.sh 的 cl_tokens 相同：日志里最后一个 "tokens used" 的下一行。
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return 0
    for index in range(len(lines) - 1, 0, -1):
        if lines[index - 1].startswith("tokens used"):
            digits = re.sub(r"[,\s]", "", lines[index])
            return int(digits) if digits.isdecimal() else 0
    return 0


rows = []
for path in sorted(root.glob("*/state.json")):
    state = json.loads(path.read_text(encoding="utf-8"))
    stage, feature = path.parent.name, state.get("feature") or "-"
    if only and only not in (stage, feature):
        continue
    runs = state.get("runs", [])
    coding = sum(int(run.get("tokens") or 0) for run in runs)
    rows.append((feature, stage, state.get("phase", "?"), len(runs), coding,
                 len(state.get("reviews", [])), int(state.get("review_tokens") or 0)))

docs = {}
for path in sorted((root / "docs").glob("*.log")):
    feature = re.sub(r"-(?:req|design|plan|acc)(?:-cr\d+)?$", "", path.stem)
    if only and only != feature:
        continue
    docs[feature] = docs.get(feature, 0) + log_tokens(path)

print("功能\t阶段\t状态\t运行次数\t写代码\t审查次数\t审查")
totals = {}
for feature, stage, phase, run_count, coding, review_count, review in rows:
    print(f"{feature}\t{stage}\t{phase}\t{run_count}\t{coding}\t{review_count}\t{review}")
    total = totals.setdefault(feature, [0, 0])
    total[0] += coding
    total[1] += review
for feature, tokens in sorted(docs.items()):
    print(f"{feature}\t(文档审查)\t-\t-\t0\t-\t{tokens}")
    totals.setdefault(feature, [0, 0])[1] += tokens
if len(totals) > 1 or (totals and "-" not in totals):
    for feature, (coding, review) in sorted(totals.items()):
        print(f"小计\t{feature}\t-\t-\t{coding}\t-\t{review}")
coding = sum(value[0] for value in totals.values())
review = sum(value[1] for value in totals.values())
print(f"stages={len(rows)} coding_tokens={coding} review_tokens={review} total_tokens={coding + review}")
PY
