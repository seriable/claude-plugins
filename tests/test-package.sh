#!/usr/bin/env bash
printf 'CL-T30 插件清单、版本号和文档引用一致\n'
. "$(dirname "$0")/lib.sh"

cl_py - "$(cl_native_path "$TEST_ROOT")" <<'PY'
import json
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
plugin = root / "plugins" / "codex-lead"
skill = plugin / "skills" / "workflow"
errors = []


def read(path):
    return path.read_text(encoding="utf-8")


# 版本号：plugin.json、marketplace.json 的两处、CHANGELOG 最新一节必须一致。
version = json.loads(read(plugin / ".claude-plugin" / "plugin.json"))["version"]
market = json.loads(read(root / ".claude-plugin" / "marketplace.json"))
entries = [item for item in market["plugins"] if item["name"] == "codex-lead"]
if len(entries) != 1 or entries[0]["version"] != version or market["metadata"]["version"] != version:
    errors.append(f"marketplace.json 的版本与 plugin.json（{version}）不一致")
latest = re.search(r"(?m)^## (\d+\.\d+\.\d+)$", read(plugin / "CHANGELOG.md"))
if not latest or latest[1] != version:
    errors.append(f"CHANGELOG 最新一节不是 {version}")
if not (root / entries[0]["source"]).is_dir():
    errors.append("marketplace.json 的 source 目录不存在")

# SKILL.md：章节齐全，frontmatter 有 name 和 description。
text = read(skill / "SKILL.md")
if not re.match(r"---\nname: workflow\ndescription: .+\n---\n", text):
    errors.append("SKILL.md 的 frontmatter 不完整")
sections = [int(number) for number in re.findall(r"(?m)^## (\d+)\. ", text)]
if sections != list(range(12)):
    errors.append(f"SKILL.md 的章节应为 0–11，实际是 {sections}")

# 文档里提到的脚本、模板、参考文件都要存在；命令文件要有 description。
documents = [skill / "SKILL.md", *sorted((skill / "references").glob("*.md")),
             *sorted((plugin / "commands").glob("*.md")), plugin / "agents" / "reviewer.md",
             *sorted((skill / "templates").glob("*.md"))]
for document in documents:
    body = read(document)
    for name in set(re.findall(r"(?<![\w./-])([a-z][a-z-]*\.sh)\b", body)):
        if not (skill / "scripts" / name).is_file():
            errors.append(f"{document.name} 提到不存在的脚本 {name}")
    for folder, name in set(re.findall(r"\b(templates|references)/([a-z-]+\.md)\b", body)):
        if not (skill / folder / name).is_file():
            errors.append(f"{document.name} 提到不存在的文件 {folder}/{name}")
# 脚本调用的每个状态事务都有对应的文件，反过来也没有多余的。
used = set()
for script in (skill / "scripts").glob("*.sh"):
    used.update(re.findall(r"cl_state_op ([a-z][a-z-]*) ", read(script)))
used.update(re.findall(r'state_access\("_op", "([a-z][a-z-]*)"', read(skill / "scripts" / "merge.py")))
present = {path.stem for path in (skill / "scripts" / "ops").glob("*.py")}
if used != present:
    errors.append(f"状态事务不一致：只被调用 {sorted(used - present)}，只有文件 {sorted(present - used)}")

commands = sorted(path.stem for path in (plugin / "commands").glob("*.md"))
for name in commands:
    if not re.match(r"---\n(?:.*\n)*?description: .+\n(?:.*\n)*?---\n", read(plugin / "commands" / f"{name}.md")):
        errors.append(f"命令 {name} 缺少 description")
for document in (skill / "SKILL.md", root / "README.md", root / "README.en.md", plugin / "README.md"):
    for name in set(re.findall(r"/codex-lead:([a-z]+)", read(document))):
        if name not in commands:
            errors.append(f"{document.name} 提到不存在的命令 /codex-lead:{name}")

for error in errors:
    print(error, file=sys.stderr)
sys.exit(1 if errors else 0)
PY
