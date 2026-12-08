"""发布一份 Codex 审查报告。

用法：review-render.py publish <草稿> <报告.md> <报告.json>
      review-render.py rows <报告.json> <编号前缀>

publish：草稿是符合 templates/review-schema.json 的 JSON 时，保存 JSON 并渲染成固定格式的 Markdown；
否则按原样当作 Markdown 报告发布（模型提供方不支持结构化输出时的退路）。输出一行 `<意见数> <json|markdown>`。
rows：把 JSON 报告转成 triage.md 表格的行，结论和理由留空给主控填。
"""
import json
from pathlib import Path
import re
import sys

sys.stdout.reconfigure(newline="\n")


def parse(text):
    try:
        value = json.loads(text)
    except ValueError:
        return None
    if not isinstance(value, dict) or not isinstance(value.get("findings"), list):
        return None
    if not all(isinstance(item, dict) for item in value["findings"]):
        return None
    return value


def render(report):
    order = {"blocker": 0, "major": 1, "minor": 2}
    findings = sorted(report["findings"], key=lambda item: order.get(item.get("severity"), 3))
    lines = ["### Findings"]
    if not findings:
        lines.append("None.")
    for item in findings:
        lines.append(f"- **[severity: {item.get('severity', '?')}] [trigger: {item.get('trigger', '?')}] "
                     f"{item.get('title', '')}** — `{item.get('location', '')}`")
        lines.append(f"  - Problem: {item.get('problem', '')}")
        lines.append(f"  - Scenario: {item.get('scenario', '')}")
        lines.append(f"  - Fix: {item.get('fix', '')}")
    limitations = [item for item in report.get("known_limitations") or [] if isinstance(item, dict)]
    if limitations:
        lines += ["", "### Known limitations"]
        lines += [f"- {item.get('case', '')} — {item.get('location', '')}" for item in limitations]
    disputes = [item for item in report.get("disputes") or [] if isinstance(item, dict)]
    if disputes:
        lines += ["", "### Disputes"]
        for item in disputes:
            evidence = f" — {item.get('evidence')}" if item.get("evidence") else ""
            lines.append(f"- {item.get('id', '')}: {item.get('verdict', '')}{evidence}")
    lines += ["", "### Checked", str(report.get("checked", ""))]
    return "\n".join(lines) + "\n"


def cell(text):
    return " ".join(str(text).split()).replace("|", "\\|")


action = sys.argv[1]
if action == "publish":
    draft, markdown, structured = map(Path, sys.argv[2:5])
    text = draft.read_text(encoding="utf-8-sig")
    report = parse(text)
    if report is None:
        if structured.exists():
            structured.unlink()
        markdown.write_text(text, encoding="utf-8", newline="\n")
        count = len(re.findall(r"(?m)^[ \t]*- \*\*\[(?:severity|严重度)", text))
        print(count, "markdown")
    else:
        structured.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n",
                              encoding="utf-8", newline="\n")
        markdown.write_text(render(report), encoding="utf-8", newline="\n")
        print(len(report["findings"]), "json")
elif action == "rows":
    report = parse(Path(sys.argv[2]).read_text(encoding="utf-8"))
    if report is None:
        sys.exit("不是结构化的审查报告")
    prefix = sys.argv[3]
    for number, item in enumerate(report["findings"], 1):
        print(f"| {prefix}-{number} | codex | {cell(item.get('severity', ''))} | {cell(item.get('trigger', ''))} "
              f"| {cell(item.get('title', ''))}（{cell(item.get('location', ''))}） |  |  |")
    base = len(report["findings"])
    for number, item in enumerate(report.get("known_limitations") or [], base + 1):
        print(f"| {prefix}-{number} | codex | — | constructed | {cell(item.get('case', ''))}"
              f"（{cell(item.get('location', ''))}） | 已知限制 |  |")
else:
    sys.exit("用法：review-render.py publish <草稿> <报告.md> <报告.json> | rows <报告.json> <编号前缀>")
