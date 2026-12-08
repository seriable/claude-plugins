action, value, reason = args
if not exists:
    raise ValueError(f"阶段没有状态文件：{stage}")
statuses = state["addenda"]
folder = directory / "addenda"
if action == "add":
    data = Path(value).read_bytes()
    data.decode("utf-8-sig")
    folder.mkdir(exist_ok=True)
    # 保留已有文件的编号，即使上次在更新索引前中断。
    used = set(statuses) | {path.stem for path in folder.glob("*.md")}
    number = f"{max((int(key) for key in used if key.isdecimal()), default=0) + 1:02d}"
    atomic_write(folder / f"{number}.md", data)
    status = "pending"
else:
    number = value.lstrip("0").zfill(2) if re.fullmatch(r"[0-9]+", value) else value
    if number not in statuses:
        known = "、".join(sorted(statuses, key=int)) or "无"
        raise ValueError(f"未知补充说明编号 {value}，已有编号：{known}")
    if statuses[number] != "included":
        raise ValueError(f"补充说明 {number} 必须先纳入一次运行")
    running = state["runs"][-1] if state["phase"] == "running" and state["runs"] else {}
    if number in running.get("addenda", []):
        raise ValueError(f"运行结束后才能核对补充说明 {number}")
    if action == "defer":
        if not reason.strip():
            raise ValueError("延期需要填写理由")
        atomic_write(folder / f"{number}.reason.md", (reason.rstrip() + "\n").encode("utf-8"))
        status = "deferred"
    else:
        status = "confirmed"
statuses[number] = status
print(number, status)
