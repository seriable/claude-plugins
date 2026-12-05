#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

locked=0
if [[ "${1:-}" = _locked ]]; then locked=1; shift; fi
run_args=("$@")

usage() {
  echo "用法：run-codex.sh <run-name> <worktree-dir-name|path> [--brief <file>] [--resume <session-id>]" >&2
  exit 1
}
[[ "$#" -ge 2 ]] || usage
name="$1"; target="$2"; shift 2
cl_stage_name "$name"
brief=; resume=
while [[ "$#" -gt 0 ]]; do
  [[ "$#" -ge 2 && -n "$2" ]] || usage
  case "$1" in
    --brief) brief="$2" ;;
    --resume) [[ "$2" != -* ]] || usage; resume="$2" ;;
    *) usage ;;
  esac
  shift 2
done

wt="$(cl_worktree_path "$target")"
[[ -d "$wt" ]] || { echo "找不到 worktree：$wt" >&2; exit 1; }
wt="$(git -C "$wt" rev-parse --show-toplevel)"
wt="$(cl_shell_path "$wt")"
lock_script="$CL_SKILL_DIR/scripts/lock.sh"
run_lock="codex-$(cl_py -c 'import hashlib, os, sys; print(hashlib.sha256(os.path.normcase(os.path.realpath(sys.argv[1])).encode()).hexdigest()[:24])' "$(cl_native_path "$wt")")"
if [[ "$locked" = 0 ]]; then
  if ! stage="$(cl_resolve_stage "$name" "$wt")"; then stage="$name"; fi
  exec bash "$lock_script" _run "$run_lock" --codex-stage "$stage" -- bash "$CL_SKILL_DIR/scripts/run-codex.sh" _locked "${run_args[@]}"
fi
[[ "${CL_LOCK_ACTIVE:-}" = "$run_lock" ]] || exit 1
if stage="$(cl_resolve_stage "$name" "$wt")"; then
  [[ -n "$brief" || ! -f "$CL_RUNS/$stage/brief.md" ]] || brief="$CL_RUNS/$stage/brief.md"
else
  [[ "$?" = 1 ]] || exit 1
  stage=
fi
brief="${brief:-$CL_RUNS/$name.md}"
[[ -f "$brief" ]] || { echo "找不到任务说明：$brief" >&2; exit 1; }

main_before="$(git --no-optional-locks -C "$CL_REPO" status --porcelain)"
pre="$(bash "$CL_SKILL_DIR/scripts/snapshot.sh" --worktree "$wt")"
pre_tree="$(git -C "$wt" rev-parse "$pre^{tree}")"
escaped_lock="${lock_script//\'/\'\\\'\'}"
full_suite="If you run the full test suite, run it under the project lock with bash '$escaped_lock' run full-suite -- <command>."
included=0

if [[ -n "$stage" ]]; then
  # Git Bash 的 shell PID 与 Windows 原生 PID 不一定相同。
  owner="$$"
  if [[ -r "/proc/$$/winpid" ]]; then owner="$(cat "/proc/$$/winpid")"; fi
  started="$(cl_state_edit "$stage" "$(cl_native_path "$brief")" "$pre" "$owner" \
    "$(cl_native_path "$lock_script")" "$full_suite" "$resume" "$name" "$run_lock" <<'PY'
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
PY
)"
  read -r round_number included <<<"$started"
  run_id="$stage-r$round_number"
  prefix="$CL_RUNS/$stage/logs/$run_id"
else
  mkdir -p "$CL_RUNS"
  run_id="$name"
  prefix="$CL_RUNS/$name"
  prompt_temp="$(mktemp "$CL_RUNS/.prompt.XXXXXXXX")"
  trap 'rm -f -- "$prompt_temp"' EXIT
  {
    printf '%s\n\n' "$full_suite"
    cat "$brief"
  } >"$prompt_temp"
  mv -f -- "$prompt_temp" "$prefix.prompt.md"
  printf '%s\n' "$pre" >"$prefix.pre"
fi

log="$prefix.log"; last="$prefix-last.txt"
rm -f -- "$last" "$prefix.session" "$prefix.exit" "$prefix.post"
code=0
if [[ -n "$resume" ]]; then
  (cd "$wt" && codex exec resume "$resume" --dangerously-bypass-approvals-and-sandbox \
    -o "$last" -) <"$prefix.prompt.md" >"$log" 2>&1 || code=$?
else
  (cd "$wt" && codex exec --dangerously-bypass-approvals-and-sandbox -C "$wt" \
    -o "$last" -) <"$prefix.prompt.md" >"$log" 2>&1 || code=$?
fi

session="$(grep -a -m 1 -oE 'session id: [0-9a-f-]+' "$log" | awk '{print $3}' || true)"
session="${session:-$resume}"
printf '%s\n' "$session" >"$prefix.session"
printf '%s\n' "$code" >"$prefix.exit"
post=; changed=0; reason=
if post="$(bash "$CL_SKILL_DIR/scripts/snapshot.sh" --worktree "$wt")" &&
   post_tree="$(git -C "$wt" rev-parse "$post^{tree}")"; then
  [[ "$pre_tree" = "$post_tree" ]] || changed=1
else
  reason=snapshot-failed
fi
printf '%s\n' "$post" >"$prefix.post"
if [[ "$code" != 0 ]]; then reason="exit-$code"
elif [[ -z "$reason" && "$changed" = 0 ]]; then reason=no-change
fi

if [[ -n "$stage" ]]; then
  # 旧工作流仍按调用名称从平铺目录读取这些运行产物。
  cp -- "$log" "$CL_RUNS/$name.log"
  if [[ -f "$last" ]]; then cp -- "$last" "$CL_RUNS/$name-last.txt"
  else rm -f -- "$CL_RUNS/$name-last.txt"
  fi
  cp -- "$prefix.session" "$CL_RUNS/$name.session"
  cl_state_edit "$stage" "$run_id" "$post" "$code" "$session" "$reason" <<'PY'
run_id, post, code, session, reason = args
run = state["runs"][-1]
if run["id"] != run_id or state["phase"] != "running":
    raise ValueError(f"运行状态已变更，请查看日志：{run_id}")
run.update(post=post, exit=int(code), session=session, ended=now())
if reason:
    run["reason"] = reason
    state["stall_reason"] = reason
    state["phase"] = "stalled"
else:
    state["phase"] = "review"
PY
fi

main_changed=0
if ! main_after="$(git --no-optional-locks -C "$CL_REPO" status --porcelain)" ||
   [[ "$main_before" != "$main_after" ]]; then
  echo "警告：主仓库状态有变化，请核对 git status"
  main_changed=1
fi
echo "运行日志：$log"
[[ -z "$reason" ]] || echo "运行停工：$reason"
cl_summary "exit=$code" "session=$session" "changed=$changed" "addenda_included=$included" \
  "run=$run_id" "reason=$reason" "main_changed=$main_changed"
if [[ "$code" != 0 ]]; then exit "$code"; fi
if [[ -n "$reason" ]]; then exit 1; fi
