#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/merge-verify.sh"
merge_setup

merge_completed() {
  local intended pending
  intended="$(merge_tx get commit_oid)"
  pending="$(merge_git_head)"
  [[ -n "$intended" && "$(git symbolic-ref --quiet HEAD)" = "refs/heads/$main_branch" &&
     "$(git rev-parse HEAD)" = "$intended" &&
     "$(git rev-list --parents -n 1 "$intended" | cut -d ' ' -f2-)" = "$main $target" &&
     "$(git rev-parse "$intended^{tree}")" = "$verified_tree" &&
     ( -z "$pending" || "$pending" = "$target" ) ]]
}

commit_candidate() {
  local source
  source="$(cat <<'PY'
import json
from pathlib import Path
import subprocess
import sys
import tempfile

def commit_verified(repo, transaction, expected_tree, message, *identity):
    path = Path(transaction)
    record = json.loads(path.read_text(encoding="utf-8"))
    main, target = record["main"], record["target"]
    ref = f'refs/heads/{record["main_branch"]}'
    git = ["git", "-C", repo, *identity]

    def value(*command):
        return subprocess.check_output([*git, *command]).decode("utf-8").strip()

    def require_candidate():
        if (value("symbolic-ref", "HEAD") != ref or
                value("rev-parse", "--verify", ref) != main or
                value("rev-parse", "--verify", "MERGE_HEAD") != target or
                value("write-tree") != expected_tree or subprocess.call([*git, "diff", "--quiet"])):
            raise ValueError("待合入内容已变化，主分支保持不变")

    require_candidate()
    if subprocess.call([*git, "hook", "run", "--ignore-missing", "pre-commit"]):
        raise ValueError("pre-commit 钩子失败，合入事务仍保留")
    require_candidate()

    with tempfile.TemporaryDirectory(prefix="codex-lead-message-") as directory:
        msg = Path(directory) / "COMMIT_EDITMSG"
        msg.write_bytes((message + "\n").encode("utf-8"))
        if subprocess.call([*git, "hook", "run", "--ignore-missing", "commit-msg", "--", str(msg)]):
            raise ValueError("commit-msg 钩子失败，合入事务仍保留")
        require_candidate()
        # 固定树写入对象，记录意图之后才对原有分支做 compare-and-swap。
        commit = value("commit-tree", expected_tree, "-p", main, "-p", target, "-F", str(msg))
    record["commit_oid"] = commit
    temporary = path.with_name(".transaction.tmp")
    temporary.write_text(json.dumps(record, ensure_ascii=False) + "\n", encoding="utf-8")
    temporary.replace(path)
    if subprocess.call([*git, "update-ref", "-m", "codex-lead merge", ref, commit, main]):
        raise ValueError("主分支已变化或无法更新，合入事务仍保留")

try:
    if "state" in globals():
        # 阶段锁覆盖最后一轮状态核对和分支更新。
        repo, transaction, *_ = args
        txn = json.loads(Path(transaction).read_text(encoding="utf-8"))
        git = ["git", "-C", repo]
        if any(status in ("pending", "included") for status in state["addenda"].values()):
            raise ValueError("仍有 pending 或 included 补充说明，合入事务仍保留")
        reviewed = state["reviewed_commit"]
        if not reviewed or state.get("review_in_progress"):
            raise ValueError("阶段候选内容需要补审")
        def tree(commit):
            return subprocess.run([*git, "rev-parse", "--verify", "--quiet", "--end-of-options",
                                   f"{commit}^{{tree}}"], stdout=subprocess.PIPE)
        actual, reviewed_tree = tree(txn["target"]), tree(reviewed)
        if actual.returncode or reviewed_tree.returncode or actual.stdout != reviewed_tree.stdout:
            raise ValueError("阶段候选内容需要补审")
        commit_verified(*args)
    else:
        commit_verified(*sys.argv[1:])
except (ValueError, subprocess.CalledProcessError) as error:
    print(f"合入提交失败：{error}", file=sys.stderr)
    sys.exit(1)
PY
)"
  local repo
  repo="$(cl_native_path "$CL_REPO")"
  if [[ -n "$stage" ]]; then
    cl_state_edit "$stage" "$repo" "$merge_native" "$verified_tree" "$1" ${CL_GIT_ID[@]+"${CL_GIT_ID[@]}"} <<<"$source"
  else
    cl_py -c "$source" "$repo" "$merge_native" "$verified_tree" "$1" ${CL_GIT_ID[@]+"${CL_GIT_ID[@]}"}
  fi
}

finish_commit() {
  local previous_phase="$finish" result
  [[ "$finish" != abort ]] || merge_error "正在撤销合并，请重试 merge-finish.sh abort"
  merge_require_auto_tree
  if [[ "$previous_phase" = commit ]] && merge_completed; then
    result="$(git rev-parse HEAD)"
  else
    [[ -n "$target" ]] && merge_match_pending ||
      merge_error "没有通过合入验证的 Git 合并，请先执行 merge-verify.sh --resume"
    merge_tx observe resume
    [[ -n "$verified_tree" ]] || merge_error "合入验证尚未完成，请先执行 merge-verify.sh --resume"
    git diff --quiet || merge_error "主工作区有未暂存的改动"
    candidate_tree="$(git write-tree)"
    [[ "$candidate_tree" = "$verified_tree" ]] ||
      merge_error "待提交内容已经变化，请重新执行 merge-verify.sh --resume"
    pending_addenda=0 open_disputes=0 blocked=0 needs_delta_review=0 merge_differs=0
    merge_gate
    merge_inspect_result
    merge_result_gates
    [[ "$blocked" = 0 && "$needs_delta_review" = 0 ]] || merge_error "检查未放行，合入事务仍保留"
    [[ "$rerun_approval" != missing ]] || merge_error "缺少本次重跑批准，合入事务仍保留"
    merge_tx set finish commit
    if ! commit_candidate "$1"; then
      # Git may have committed successfully before a later state write failed.
      if merge_match_main; then merge_tx set finish "" commit_oid ""; fi
      merge_error "合并提交失败，事务仍保留"
    fi
    merge_completed || merge_error "合并提交与验证记录不一致，请核对 Git"
    result="$(git rev-parse HEAD)"
  fi
  if [[ -n "$(merge_git_head)" ]]; then git merge --quit; fi
  merge_mark merged "$main $result"
  merge_clear
  echo "合入完成：$result"
  cl_summary "merged=$result" "verified_main=$main"
}

finish_abort() {
  if [[ "$finish" = commit ]] && merge_completed; then
    merge_error "合并已经提交，请重试 merge-finish.sh commit 以记录结果"
  fi
  merge_match_main || merge_error "主工作区 HEAD 与事务记录不符，保留合入事务"
  if [[ -n "$(merge_git_head)" ]]; then
    merge_match_pending || merge_error "MERGE_HEAD 与事务记录不符，保留合入事务"
    merge_tx set finish abort
    git merge --abort
  else
    git diff --cached --quiet ||
      merge_error "主工作区仍有暂存改动，请核对 Git；合入事务仍保留"
    merge_tx set finish abort
  fi
  merge_mark abort "$prior_phase"
  merge_clear
  echo "合入事务已撤销"
  cl_summary aborted=1
}

if [[ "${1:-}" = _locked && "${CL_LOCK_ACTIVE:-}" = "$merge_lock-operation" ]]; then
  shift
  if [[ ! -f "$merge_file" && -d "$(dirname "$merge_file")" ]]; then
    branch="$(merge_tx local-owner branch)"
    if [[ -n "$3" ]]; then
      [[ -n "$branch" ]] || merge_error "没有可核对分支的事务记录，拒绝撤销"
      merge_require_branch "$3"
    fi
    if [[ -n "$(merge_git_head)" ]]; then
      if [[ "$1" != abort || -z "$3" || -z "$branch" ]]; then merge_missing_journal; fi
      git merge --abort
    fi
    if [[ "$1" = abort ]]; then
      stage="$(merge_tx local-owner stage)"
      if [[ -n "$branch" && -n "$stage" && -f "$CL_RUNS/$stage/state.json" ]]; then merge_mark abort; fi
      merge_clear
      echo "缺少事务日志的合入已撤销"
      cl_summary aborted=1
      exit
    fi
  fi
  merge_load
  merge_require_branch "$3"
  case "$1" in
    commit) finish_commit "$2" ;;
    abort) finish_abort ;;
  esac
else
  usage='用法：merge-finish.sh commit "<消息>" [<branch>] | abort [<branch>]'
  action="${1:-}" message= expected=
  case "$action" in
    commit) [[ "$#" -ge 2 && -n "$2" ]] || merge_error "$usage"; message="$2"; shift 2 ;;
    abort) shift ;;
    *) merge_error "$usage" ;;
  esac
  case "$#" in
    0) ;;
    1) [[ -n "$1" && "$1" != -* ]] || merge_error "$usage"; expected="$1" ;;
    2) [[ "$1" = --branch && -n "$2" && "$2" != -* ]] || merge_error "$usage"; expected="$2" ;;
    *) merge_error "$usage" ;;
  esac
  code=0
  bash "$merge_scripts/lock.sh" _run "$merge_lock-operation" -- \
    bash "$merge_scripts/merge-finish.sh" _locked "$action" "$message" "$expected" || code=$?
  if [[ "$code" = 75 ]]; then merge_describe_holder "$expected"; fi
  exit "$code"
fi
