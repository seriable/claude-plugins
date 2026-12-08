import json
from pathlib import Path
import subprocess
import sys
import tempfile

def commit_verified(repo, transaction, expected_tree, message, *identity):
    path = Path(transaction)
    record = json.loads(path.read_text(encoding="utf-8"))
    main, target = record["main"], record["target"]
    ref = f'refs/heads/{record["main_branch"]}'
    git = ["git", "-C", repo, *identity]

    def value(*command):
        return subprocess.check_output([*git, *command]).decode("utf-8").strip()

    def require_candidate():
        if (value("symbolic-ref", "HEAD") != ref or
                value("rev-parse", "--verify", ref) != main or
                value("rev-parse", "--verify", "MERGE_HEAD") != target or
                value("write-tree") != expected_tree or subprocess.call([*git, "diff", "--quiet"])):
            raise ValueError("待合入内容已变化，主分支保持不变")

    require_candidate()
    if subprocess.call([*git, "hook", "run", "--ignore-missing", "pre-commit"]):
        raise ValueError("pre-commit 钩子失败，合入事务仍保留")
    require_candidate()

    with tempfile.TemporaryDirectory(prefix="codex-lead-message-") as directory:
        msg = Path(directory) / "COMMIT_EDITMSG"
        msg.write_bytes((message + "\n").encode("utf-8"))
        if subprocess.call([*git, "hook", "run", "--ignore-missing", "commit-msg", "--", str(msg)]):
            raise ValueError("commit-msg 钩子失败，合入事务仍保留")
        require_candidate()
        # 固定树写入对象，记录意图之后才对原有分支做 compare-and-swap。
        commit = value("commit-tree", expected_tree, "-p", main, "-p", target, "-F", str(msg))
    record["commit_oid"] = commit
    temporary = path.with_name(".transaction.tmp")
    temporary.write_text(json.dumps(record, ensure_ascii=False) + "\n", encoding="utf-8")
    temporary.replace(path)
    if subprocess.call([*git, "update-ref", "-m", "codex-lead merge", ref, commit, main]):
        raise ValueError("主分支已变化或无法更新，合入事务仍保留")

try:
    if "state" in globals():
        # 阶段锁覆盖最后一轮状态核对和分支更新。
        repo, transaction, *_ = args
        txn = json.loads(Path(transaction).read_text(encoding="utf-8"))
        git = ["git", "-C", repo]
        if any(status in ("pending", "included") for status in state["addenda"].values()):
            raise ValueError("仍有 pending 或 included 补充说明，合入事务仍保留")
        reviewed = state["reviewed_commit"]
        if not reviewed or state.get("review_in_progress"):
            raise ValueError("阶段候选内容需要补审")
        def tree(commit):
            return subprocess.run([*git, "rev-parse", "--verify", "--quiet", "--end-of-options",
                                   f"{commit}^{{tree}}"], stdout=subprocess.PIPE)
        actual, reviewed_tree = tree(txn["target"]), tree(reviewed)
        if actual.returncode or reviewed_tree.returncode or actual.stdout != reviewed_tree.stdout:
            raise ValueError("阶段候选内容需要补审")
        commit_verified(*args)
    elif __name__ == "__main__":
        commit_verified(*sys.argv[1:])
except (ValueError, subprocess.CalledProcessError) as error:
    print(f"合入提交失败：{error}", file=sys.stderr)
    sys.exit(1)
