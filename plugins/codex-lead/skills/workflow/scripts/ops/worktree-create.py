import subprocess

branch, worktree, feature, depends, repo, base = args
if exists:
    raise ValueError(f"阶段已存在：{state['stage']}")
dependencies = [item.strip() for item in depends.split(",")] if depends else []
if any(not item for item in dependencies):
    raise ValueError("--depends 需要以逗号分隔的阶段名称")
if subprocess.run(["git", "-C", repo, "worktree", "add", "-q", "-b", branch, worktree, base]).returncode:
    raise ValueError(f"无法创建工作树：{worktree}")
state.update(branch=branch, worktree=worktree, feature=feature, depends=dependencies)
for folder in ("addenda", "reviews", "logs"):
    (directory / folder).mkdir(exist_ok=True)
