"""codex-lead 的阶段状态索引：由 state.sh 调用。

_op 动作在阶段锁内执行 ops/<名称>.py。事务文件可以直接使用本模块的全局名字：
state（阶段状态，结束时写回）、args、stage、directory、exists、now、atomic_write、Path、re、json、time、sys。
"""
from contextlib import contextmanager
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import sys
import tempfile
import time

def now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def default(stage):
    return dict(stage=stage, feature="", branch="", worktree="", phase="drafted",
                round=0, owns=[], depends=[], runs=[], addenda={}, disputes={}, reviews=[], reviewed_commit="",
                verified_main="", merged_commit="", updated="")


@contextmanager
def stage_lock(directory):
    # 保留同一个锁文件供后续进程打开。内核在进程退出时释放锁。
    with (directory / ".state.lock").open("a+b") as handle:
        if os.name == "nt":
            import msvcrt
            deadline = time.monotonic() + 30
            while True:
                try:
                    handle.seek(0)
                    msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError:
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(0.05)
        else:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def read_state(path):
    with path.open(encoding="utf-8") as handle:
        value = json.load(handle)
    if not isinstance(value, dict):
        raise ValueError("state.json 必须是 JSON 对象")
    return value


def atomic_write(path, content):
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.",
                                     delete=False) as handle:
        temporary = Path(handle.name)
        try:
            handle.write(content)
            handle.close()
            os.replace(temporary, path)
        finally:
            if temporary.exists():
                temporary.unlink()


def backfill_session(directory, stage, state):
    if not state["runs"]:
        return False
    run = state["runs"][-1]
    run_id = run.get("id", "")
    if not re.fullmatch(re.escape(stage) + r"-r[0-9]+", run_id):
        return False
    logs = directory / "logs"
    session_path = logs / f"{run_id}.session"
    session = run.get("session")
    if session and session_path.is_file() and session_path.stat().st_size:
        return False
    try:
        with (logs / f"{run_id}.log").open("rb") as log:
            for line in log:
                found = re.match(rb"[ \t]*session id: ([0-9a-f-]+)[ \t\r\n]*$", line)
                if found is not None:
                    session = found[1].decode("ascii")
                    atomic_write(session_path, (session + "\n").encode("ascii"))
                    if run.get("session") != session:
                        run["session"] = session
                        return True
                    return False
    except FileNotFoundError:
        pass
    return False


def write_state(path, stage, state):
    state["stage"] = stage
    state["updated"] = now()
    atomic_write(path, (json.dumps(state, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))


def load_op(name):
    # 只执行插件自带的事务文件；CODEX_LEAD_OPS_DIR 供测试替换目录。
    if not re.fullmatch(r"[a-z][a-z-]*", name):
        raise ValueError(f"无效的事务名：{name}")
    folder = Path(os.environ.get("CODEX_LEAD_OPS_DIR") or Path(__file__).resolve().parent / "ops")
    path = folder / f"{name}.py"
    if not path.is_file():
        raise ValueError(f"未知的事务：{name}")
    return compile(path.read_text(encoding="utf-8"), str(path), "exec")


def list_stages(root):
    stages = {}
    briefs = set()
    artifact_suffix = re.compile(r"(?:\.prompt|-(?:triage|focus|review|addendum|r\d+|cr\d+(?:-codex|-claude-\d+)?))$")
    if root.is_dir():
        for path in root.iterdir():
            if path.is_dir() and (path / "state.json").is_file():
                with stage_lock(path):
                    stages[path.name] = read_state(path / "state.json")["phase"]
            elif path.is_file() and path.suffix == ".md":
                briefs.add(path.stem)

    known = briefs | stages.keys()
    for name in briefs - stages.keys():
        parent = artifact_suffix.sub("", name)
        while parent != name and parent not in known:
            ancestor = artifact_suffix.sub("", parent)
            if ancestor == parent:
                break
            parent = ancestor
        if parent != name and parent in known:
            continue
        if name.startswith("merge-") and (
            name[6:] in known or (name.startswith("merge-codex-") and name[12:] in known)
        ):
            continue
        stages[name] = "legacy"
    for name, phase in sorted(stages.items()):
        print(f"{name}\t{phase}")
    print(f"stages={len(stages)}")


def canonical_worktree(value):
    if os.name == "nt" and re.match(r"^/[a-zA-Z]/", value):
        value = f"{value[1]}:{value[2:]}"
    return os.path.normcase(str(Path(value).resolve()))


def resolve_stage(root, stage, worktree):
    if not root.is_dir():
        sys.exit(1)
    target = canonical_worktree(worktree)
    preferred = [stage, re.sub(r"-(?:cr|r)\d+(?:-codex)?$", "", stage)]
    matches = []
    for candidate in root.iterdir():
        path = candidate / "state.json"
        if not path.is_file():
            continue
        with stage_lock(candidate):
            value = read_state(path).get("worktree", "")
        if value and canonical_worktree(value) == target:
            matches.append(candidate.name)
        elif candidate.name == stage:
            raise ValueError(f"阶段 {candidate.name} 记录的工作树与指定目录不同")
    for name in preferred:
        if name in matches:
            print(name)
            return
    if len(matches) == 1:
        print(matches[0])
    elif matches:
        raise ValueError(f"工作树对应多个阶段：{', '.join(sorted(matches))}")
    else:
        sys.exit(1)


def access(action, root, stage, op, *args, emit=None):
    args = list(args)
    directory = root / stage
    path = directory / "state.json"
    reading = action in ("get", "_get")
    if reading and not path.is_file():
        raise ValueError(f"阶段没有状态文件：{stage}")
    directory.mkdir(parents=True, exist_ok=True)
    with stage_lock(directory):
        exists = path.is_file()
        state = default(stage)
        if exists:
            state.update(read_state(path))
        recovered = backfill_session(directory, stage, state)
        if recovered:
            write_state(path, stage, state)
        # A published addendum must survive an interruption before state.json is renamed.
        for note in (directory / "addenda").glob("*.md"):
            if re.fullmatch(r"[0-9]{2,}", note.stem) and note.is_file():
                state["addenda"].setdefault(note.stem, "pending")
        if reading:
            value = state[args[0]] if args else state
            if emit is not None:
                emit(value)
            return value
        if action == "set":
            key, value = args
            state[key] = json.loads(value)
        else:
            exec(load_op(op), dict(globals(), **locals()))
        write_state(path, stage, state)


def print_json(value):
    print(json.dumps(value, ensure_ascii=False))


def main():
    sys.stdout.reconfigure(newline="\n")
    sys.stderr.reconfigure(newline="\n")
    os.environ.pop("MSYS2_ARG_CONV_EXCL", None)
    action, root, stage, op, *args = sys.argv[1:]
    root = Path(root)
    try:
        if action == "list":
            list_stages(root)
        elif action == "_resolve":
            resolve_stage(root, stage, args[0])
        else:
            access(action, root, stage, op, *args, emit=print_json)
    except (KeyError, ValueError, OSError) as error:
        print(f"读取或写入阶段状态失败：{error}", file=sys.stderr)
        sys.exit(2 if action == "_resolve" else 1)


if __name__ == "__main__":
    main()
