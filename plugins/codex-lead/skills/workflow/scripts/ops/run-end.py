run_id, post, code, session, reason, tokens = args
run = state["runs"][-1]
if run["id"] != run_id or state["phase"] != "running":
    raise ValueError(f"运行状态已变更，请查看日志：{run_id}")
run.update(post=post, exit=int(code), session=session, ended=now(), tokens=int(tokens))
if reason:
    run["reason"] = reason
    state["stall_reason"] = reason
    state["phase"] = "stalled"
else:
    state["phase"] = "review"
