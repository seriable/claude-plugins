action, first, second, note = args
if not exists:
    raise ValueError(f"阶段没有状态文件：{stage}")
disputes = state.setdefault("disputes", {})
if action == "open":
    reviewer, title = first.strip(), " ".join(second.split())
    if not reviewer or not title:
        raise ValueError("复核者和标题不能为空")
    number = f"{max((int(key) for key in disputes), default=0) + 1:02d}"
    item = disputes[number] = dict(id=f"D-{stage}-{number}", title=title, reviewer=reviewer,
                                   status="open", response="", note="", opened=now(), closed="")
else:
    number = first.rsplit("-", 1)[-1]
    number = number.lstrip("0").zfill(2) if number.isdecimal() else number
    if number not in disputes or first not in (number, number.lstrip("0"), disputes[number]["id"]):
        known = "、".join(item["id"] for _, item in sorted(disputes.items(), key=lambda pair: int(pair[0]))) or "无"
        raise ValueError(f"未知争议编号 {first}，已有编号：{known}")
    item = disputes[number]
    if item["status"] != "open":
        raise ValueError(f"争议 {item['id']} 已关闭（{item['status']}）")
    if action == "respond":
        if second not in ("agree", "disagree"):
            raise ValueError("回应只能是 agree 或 disagree")
        if item["response"]:
            raise ValueError(f"争议 {item['id']} 的复核者已经回应过（{item['response']}）；仍有分歧就交用户裁决")
        item["response"] = second
        if second == "agree":
            item.update(status="agreed", closed=now())
    else:
        if second not in ("agreed", "user-decided"):
            raise ValueError("关闭状态只能是 agreed 或 user-decided")
        if second == "user-decided" and not note.strip():
            raise ValueError("user-decided 需要写明用户原话")
        item.update(status=second, note=note.strip(), closed=now())
print(item["id"], item["status"])
