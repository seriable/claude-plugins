attempt, code, changed, report, name, snapshot, base, tokens = args
state["review_tokens"] = state.get("review_tokens", 0) + int(tokens)
if state.get("review_attempt") == attempt:
    if (code, changed, report) == ("0", "0", "1"):
        state["reviews"].append(dict(id=name, base=base, reviewed_commit=snapshot, ended=now(),
                                     tokens=int(tokens)))
        state["reviewed_commit"] = snapshot
    else:
        state["reviewed_commit"] = state["review_previous"]
    for key in ("review_in_progress", "review_previous", "review_attempt"):
        state.pop(key, None)
