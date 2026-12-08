operation, value = args
if operation == "start":
    if state["phase"] == "running":
        raise ValueError("阶段仍在运行，请先核对运行记录和进程")
    if any(item in ("pending", "included") for item in state["addenda"].values()):
        raise ValueError("还有待处理的补充说明")
    if state["phase"] != "merging":
        state["phase"] = "merging"
elif operation == "merged":
    verified_main, merged_commit = value.split()
    state.update(phase="merged", verified_main=verified_main, merged_commit=merged_commit)
elif state["phase"] == "merging":
    state["phase"] = value or "review"
