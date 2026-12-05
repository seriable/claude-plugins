#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

[[ "$#" = 2 ]] || { echo "用法：brief.sh <stage> <file>" >&2; exit 1; }
stage="$1"
source_file="$(cl_native_path "$2")"

count="$(cl_state_edit "$stage" "$source_file" <<'PY'
data = Path(args[0]).read_bytes()
lines = data.decode("utf-8-sig").splitlines()
patterns = []
heading_depth = None
list_indent = None


def add_patterns(text):
    # 反引号或引号内的路径可包含空格和逗号。
    for token in re.finditer(r'`([^`]+)`|"([^"]+)"|\x27([^\x27]+)\x27|([^,`"\x27]+)', text):
        pattern = next(value for value in token.groups() if value is not None).strip()
        if token[4] is not None:
            pattern = re.sub(r"^and\s+", "", pattern, flags=re.IGNORECASE).strip()
        if pattern and pattern.lower() != "and" and pattern not in patterns:
            patterns.append(pattern)


for line in lines:
    heading = re.match(r"^\s{0,3}(#{1,6})\s+(.+?)\s*#*\s*$", line)
    item = re.match(r"^(\s*)(?:[-+*]|\d+[.)])\s+(.+)$", line)
    if heading:
        title = heading[2].strip()
        may = re.fullmatch(r"(?:\*\*)?May modify(?:\*\*)?\s*:?\s*(?:\*\*)?", title, re.IGNORECASE)
        if may:
            heading_depth = len(heading[1])
            list_indent = None
        elif heading_depth is not None and len(heading[1]) <= heading_depth:
            heading_depth = None
        if not may:
            list_indent = None
        continue
    body = item[2] if item else line.strip()
    may = re.fullmatch(r"(?:\*\*)?May modify(?:\*\*)?\s*:\s*(?:\*\*)?(.*)", body, re.IGNORECASE)
    if may:
        list_indent = len(item[1]) if item else -1
        add_patterns(may[1])
        continue
    if not body:
        continue
    if list_indent is not None:
        if item and len(item[1]) > list_indent:
            add_patterns(body)
            continue
        list_indent = None
    if heading_depth is not None:
        add_patterns(body)

atomic_write(directory / "brief.md", data)
state["owns"] = patterns
print(len(patterns))
PY
)"
echo "已保存阶段 $stage 的任务说明"
cl_summary "stage=$stage" "owns=$count"
