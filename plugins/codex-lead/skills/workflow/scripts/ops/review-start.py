snapshot, attempt = args
if not state.get("review_in_progress"):
    state["review_previous"] = state["reviewed_commit"]
state.update(reviewed_commit=snapshot, review_in_progress=True, review_attempt=attempt)
