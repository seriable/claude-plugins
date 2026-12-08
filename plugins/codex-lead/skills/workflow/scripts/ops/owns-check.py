from fnmatch import fnmatchcase
from functools import lru_cache
import subprocess

snapshot, branch = args
if not exists:
    raise ValueError(f"阶段没有状态文件：{stage}")


def git(*arguments):
    process = subprocess.run(["git", "-C", state["worktree"], *arguments],
                             stdout=subprocess.PIPE)
    if process.returncode:
        raise ValueError("无法比较归属范围")
    return process.stdout


def owned(path, pattern):
    pattern = pattern.replace("\\", "/")
    if pattern.startswith("./"):
        pattern = pattern[2:]
    if pattern.endswith("/"):
        pattern += "**"
    if not any(char in pattern for char in "*?["):
        return path == pattern or path.startswith(pattern + "/")
    parts, rules = path.split("/"), pattern.split("/")

    @lru_cache(maxsize=None)
    def match(i, j):
        if j == len(rules):
            return i == len(parts)
        if rules[j] == "**":
            return match(i, j + 1) or (i < len(parts) and match(i + 1, j))
        return i < len(parts) and fnmatchcase(parts[i], rules[j]) and match(i + 1, j + 1)

    return match(0, 0)


base = git("merge-base", snapshot, branch).decode("ascii").strip()
files = git("diff", "--name-only", "--no-renames", "-z", base, snapshot, "--")
outside = [os.fsdecode(path) for path in files.split(b"\x00") if path
           and not any(owned(os.fsdecode(path), pattern) for pattern in state["owns"])]
if outside:
    triage = directory / "triage.md"
    previous = triage.read_text(encoding="utf-8") if triage.exists() else ""
    reported = set(previous.splitlines())
    bullets = [f"- 越界文件：{json.dumps(path, ensure_ascii=False)}" for path in outside]
    unreported = [line for line in bullets if line not in reported]
    if unreported:
        section = "## 文件归属预检\n\n" + "\n".join(unreported) + "\n"
        atomic_write(triage, ((previous.rstrip() + "\n\n" if previous else "") + section).encode("utf-8"))
for filename in outside:
    print(filename.replace("\n", "\\n").replace("\r", "\\r"))
print(len(outside))
