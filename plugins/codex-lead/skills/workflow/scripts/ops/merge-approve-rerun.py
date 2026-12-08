tree, first, rerun, reason = args
state.setdefault("rerun_approvals", []).append(
    dict(tree=tree, first=first, rerun=rerun, reason=reason, approved=now()))
