import socket
import subprocess

brief, pre, owner, lock_script, full_suite, resume, run_name, run_lock = args
if state["phase"] == "merging":
    raise ValueError("阶段正在合入，先完成或撤销合入")
host = socket.gethostname()
previous = state["runs"][-1] if state["runs"] else {}
interrupted = previous and (state["phase"] == "running" or not previous.get("ended")
                            or previous.get("reason") == "interrupted")
if interrupted:
    # 迁移后的阶段可能带有原主机的进程记录。
    if not previous.get("process_lock") and previous.get("host", host) == host:
        alive = subprocess.run(["bash", lock_script, "_alive", str(previous["pid"])]).returncode
        if alive != 1:
            raise ValueError(f"无法确认上一次运行已结束：PID {previous['pid']}")
    previous["reason"] = "interrupted"

failed_without_session = previous.get("exit") not in (None, 0) and not previous.get("session")
if interrupted or failed_without_session:
    for key in previous.get("addenda", []):
        if state["addenda"].get(key) == "included":
            state["addenda"][key] = "pending"

pending = sorted((key for key, status in state["addenda"].items() if status == "pending"), key=int)
prompt = full_suite + "\n\n" + Path(brief).read_text(encoding="utf-8-sig").rstrip() + "\n"
for key in pending:
    content = (directory / "addenda" / f"{key}.md").read_text(encoding="utf-8-sig").rstrip()
    prompt += f"\n## Addendum {key}\n\n{content}\n"

round_number = state["round"] + 1
run_id = f"{stage}-r{round_number}"
logs = directory / "logs"
logs.mkdir(exist_ok=True)
atomic_write(logs / f"{run_id}.prompt.md", prompt.encode("utf-8"))
atomic_write(logs / f"{run_id}.pre", (pre + "\n").encode("ascii"))
for key in pending:
    state["addenda"][key] = "included"
state["round"] = round_number
state["phase"] = "running"
state.pop("stall_reason", None)
state["runs"].append(dict(id=run_id, name=run_name, pid=int(owner), host=host,
                          process_lock=run_lock,
                          started=now(), ended="", exit=None, session=resume,
                          writers=["codex"], addenda=pending, pre=pre, post=""))
print(round_number, len(pending))
