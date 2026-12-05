#!/usr/bin/env bash
# merge-finish.sh source 本文件，复用事务记录和 Git 状态核对。

merge_setup() {
  local scripts
  scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  . "$scripts/env.sh"
  . "$scripts/lib.sh"
  cl_python
  cd "$CL_REPO"
  merge_scripts="$scripts"
  merge_lock="merge-$(cl_py -c 'import hashlib, os, sys; print(hashlib.sha256(os.path.normcase(os.path.realpath(sys.argv[1])).encode()).hexdigest()[:24])' "$(cl_native_path "$CL_REPO")")"
  merge_file="${CL_LOCKS:-${CODEX_LEAD_HOME:-$HOME/.codex-lead}/locks}/$merge_lock/transaction.json"
  merge_native="$(cl_native_path "$merge_file")"
}

merge_error() {
  echo "$1" >&2
  exit "${2:-1}"
}

merge_tx() {
  cl_py - "$merge_native" "$@" <<'PY'
import json
from pathlib import Path
import re
import socket
import subprocess
import sys
import uuid

path, action, *args = sys.argv[1:]
path = Path(path)
if action == "create":
    branch, main_branch, main, worktree, stage, log = args
    print(json.dumps(dict(branch=branch, main_branch=main_branch, main=main,
                          worktree=worktree, stage=stage, log=log, target="", tree="",
                          finish="", prior_phase="", conflicts=[], auto_tree=""), ensure_ascii=False))
elif action == "record-id":
    print(uuid.uuid4().hex)
elif action in ("owner", "local-owner", "recover"):
    owner = json.loads(path.with_name("owner.json").read_text(encoding="utf-8"))
    if action != "owner" and (not owner.get("persistent") or owner.get("host") != socket.gethostname()):
        sys.exit("无法确认本机持有该合入事务")
    if action == "recover":
        txn = json.loads(args[0])
        if path.exists() or owner.get("branch") != txn["branch"]:
            sys.exit("无法确认中断事务的分支")
        tmp = path.with_name(".transaction.tmp")
        tmp.write_text(json.dumps(txn, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        tmp.replace(path)
    else:
        print(owner.get(args[0], ""))
else:
    with path.open(encoding="utf-8") as handle:
        txn = json.load(handle)
    if action == "get":
        value = txn.get(args[0], "")
        print(value)
    elif action == "auto-tree":
        tree = txn.get("auto_tree")
        if not isinstance(tree, str) or not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", tree):
            sys.exit(1)
        print(tree)
    elif action == "load":
        lock = json.loads(path.with_name("owner.json").read_text(encoding="utf-8"))
        if not lock.get("persistent") or lock.get("host") != socket.gethostname():
            sys.exit("无法确认本机持有该合入事务")
        for key in args:
            sys.stdout.buffer.write(str(txn[key]).encode("utf-8") + b"\0")
    elif action == "results":
        line = " ".join(str(txn.get(key, "missing")) for key in args)
        sys.stdout.buffer.write(line.encode("utf-8") + b"\n")
    elif action == "approval":
        tree, first, rerun = (txn.get(key) for key in ("tree", "test_record", "rerun_record"))
        if tree and first and rerun:
            print(f"CL_RERUN: approved tree={tree} first={first} rerun={rerun}")
    else:
        if action == "observe":
            source = args[0]
            recorded = txn.get("conflicts", [])
            options = ["--unmerged"]
            if source == "resume" and not txn.get("observed_merge"):
                options.append("--resolve-undo")
            records = subprocess.check_output(["git", "ls-files", "-z", *options]).split(b"\0")
            found = {entry.split(b"\t", 1)[1].decode("utf-8", "backslashreplace")
                     for entry in records if entry}
            if not txn.get("observed_merge") and source == "clean":
                txn["auto_tree"] = subprocess.check_output(["git", "write-tree"]).decode().strip()
            txn["conflicts"] = sorted(found.union(recorded))
            txn["observed_merge"] = True
        else:
            for key, value in zip(args[::2], args[1::2]):
                txn[key] = value
            if action == "reset":
                txn["active_step"] = ""
                for key in list(txn):
                    if key.endswith(("_exit", "_failures", "_record")):
                        del txn[key]
        tmp = path.with_name(".transaction.tmp")
        tmp.write_text(json.dumps(txn, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        tmp.replace(path)
PY
}

merge_git_head() {
  git rev-parse --verify -q MERGE_HEAD || true
}

merge_match_main() {
  [[ "$(git symbolic-ref --quiet --short HEAD)" = "$main_branch" &&
     "$(git rev-parse HEAD)" = "$main" ]]
}

merge_match_pending() {
  merge_match_main && [[ "$(merge_git_head)" = "$target" ]]
}

merge_require_auto_tree() {
  local tree
  if ! tree="$(merge_tx auto-tree)" || [[ "$(git cat-file -t "$tree" 2>/dev/null)" != tree ]]; then
    printf '缺少原始自动合并树或其对象无效，无法验证当前合入事务。请先运行 merge-finish.sh abort %q，再运行 merge-verify.sh %q 重新验证。\n' "$branch" "$branch" >&2
    exit 1
  fi
}

merge_observe_pending() {
  merge_require_auto_tree
  merge_tx observe resume
}

merge_missing_journal() {
  printf '存在持久合入锁和 MERGE_HEAD，但缺少 transaction.json，无法核验合入。请运行 merge-finish.sh abort %q。\n' "$branch" >&2
  exit 1
}

merge_load() {
  [[ -f "$merge_file" ]] || merge_error "没有可恢复的合入事务"
  local value values=()
  while IFS= read -r -d '' value; do
    values+=("$value")
  done < <(merge_tx load branch main_branch main worktree stage log target tree finish prior_phase)
  [[ "${#values[@]}" = 10 ]] || merge_error "无法读取合入事务记录"
  branch="${values[0]}"
  main_branch="${values[1]}"
  main="${values[2]}"
  wt="${values[3]}"
  stage="${values[4]}"
  log="${values[5]}"
  target="${values[6]}"
  verified_tree="${values[7]}"
  finish="${values[8]}"
  prior_phase="${values[9]}"
}

merge_find_stage() {
  cl_py - "$(cl_native_path "$CL_RUNS")" "$1" <<'PY'
import json
from pathlib import Path
import sys

root, branch = sys.argv[1:]
stages = []
for path in Path(root).glob("*/state.json"):
    try:
        with path.open(encoding="utf-8") as handle:
            current = json.load(handle)
    except FileNotFoundError:
        continue
    if current.get("branch") == branch:
        stages.append(path.parent.name)
if len(stages) > 1:
    sys.exit(f"分支对应多个阶段：{branch}")
if stages:
    print(stages[0])
PY
}

merge_gate() {
  local flags reviewed state triage_path target_tree
  if [[ -n "$stage" ]]; then
    state="$(cl_state_get "$stage")"
    triage_path="$CL_RUNS/$stage/triage.md"
  else
    state='{}'
    triage_path="$CL_RUNS/${branch##*/}-triage.md"
  fi
  flags="$(cl_py -c '
import json, pathlib, re, sys
s = json.load(sys.stdin)
p = pathlib.Path(sys.argv[1])
triage = p.read_text(encoding="utf-8") if p.is_file() else ""
pending = any(x in ("pending", "included") for x in s.get("addenda", {}).values())
status = re.search(r"(?im)^\s*(?:(?:[-*>#+]|\d+\.)\s*)*(?:status|状态)\s*[:：]\s*open\s*$",
                   triage.replace("**", "").replace("`", ""))
table = any(re.search(r"\bD-[^|\s]+", row) and
            any(cell.strip(" *`").lower() == "open" for cell in row.split("|"))
            for row in triage.splitlines() if "|" in row)
print(int(pending), int(bool(status or table)),
      "-" if s.get("review_in_progress") else s.get("reviewed_commit") or "-")
' "$(cl_native_path "$triage_path")" <<<"$state")"
  read -r pending_addenda open_disputes reviewed <<<"$flags"
  if [[ "$pending_addenda" = 1 ]]; then
    echo "合入阻断：仍有 pending 或 included 补充说明"
    blocked=1
  fi
  if [[ "$open_disputes" = 1 ]]; then
    echo "合入阻断：triage.md 仍有 open 争议"
    blocked=1
  fi
  if [[ -n "$stage" && -n "${candidate_tree:-}" ]]; then
    target_tree="$(git rev-parse "$target^{tree}")"
    if [[ "$(git rev-parse --verify -q --end-of-options "$reviewed^{tree}" 2>/dev/null || true)" != "$target_tree" ]]; then
      echo "阶段候选内容需要补审（reviewed_commit=$reviewed）"
      needs_delta_review=1
    fi
  fi
}

merge_inspect_result() {
  local result differs unreviewed conflicted
  result="$(cl_py - "$merge_native" "$candidate_tree" <<'PY'
import json
from pathlib import Path
import subprocess
import sys

path, candidate = sys.argv[1:]
txn = json.loads(Path(path).read_text(encoding="utf-8"))


def changed(parent):
    result = subprocess.check_output(["git", "diff-tree", "--name-only", "--no-renames",
                                      "-r", "-z", parent, candidate, "--"])
    return {path.decode("utf-8", "backslashreplace") for path in result.split(b"\0") if path}


main_diff = changed(txn["main"])
stage_diff = changed(txn["target"])
different_from_both = main_diff & stage_diff
conflicts = set(txn.get("conflicts", []))
auto_tree = txn.get("auto_tree")
manual = changed(auto_tree) if auto_tree else set()
for title, paths in (("合并结果与两侧都不同", different_from_both),
                     ("合入阻断：未经审查的冲突路径", conflicts),
                     ("合入阻断：自动合并后被改动的路径", manual - conflicts)):
    for name in sorted(paths):
        print(f"{title}：{json.dumps(name, ensure_ascii=False)}", file=sys.stderr)
print(int(bool(stage_diff or conflicts)), int(bool(conflicts or manual)), int(bool(conflicts)))
PY
)"
  read -r differs unreviewed conflicted <<<"$result"
  if [[ "$differs" = 1 ]]; then
    echo "合并结果与阶段候选不同或含有冲突"
    merge_differs=1
  fi
  if [[ "$unreviewed" = 1 ]]; then blocked=1; fi
  if [[ "$conflicted" = 1 ]]; then merge_conflict_guidance; fi
}

merge_conflict_guidance() {
  printf '请先运行 merge-finish.sh abort %q\n' "$branch" >&2
  printf '再在阶段分支合入基线 %q，解决冲突并完成审查，然后重新运行 merge-verify.sh %q\n' "$main_branch" "$branch" >&2
}

merge_mark() {
  [[ -n "$stage" ]] || return 0
  cl_state_edit "$stage" "$1" "${2:-}" <<'PY'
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
PY
}

merge_clear() {
  bash "$merge_scripts/lock.sh" _release "$merge_lock"
}

merge_rerun_approval() {
  local approval triage_path
  approval="$(merge_tx approval)"
  if [[ -z "$approval" ]]; then
    echo "首次全量或重跑缺少运行记录，请重新验证"
    return 1
  fi
  if [[ -n "$stage" ]]; then triage_path="$CL_RUNS/$stage/triage.md"
  else triage_path="$CL_RUNS/${branch##*/}-triage.md"
  fi
  if cl_py - "$(cl_native_path "$triage_path")" "$approval" <<'PY'
from pathlib import Path
import re
import sys

path, approval = sys.argv[1:]
path = Path(path)
triage = path.read_text(encoding="utf-8") if path.is_file() else ""
pattern = re.compile(r"(?<![\w-])" + re.escape(approval) + r"(?=$|[\s|`])")
sys.exit(not any(pattern.search(line) for line in triage.splitlines()))
PY
  then return 0
  fi
  printf '首次全量失败且重跑通过。核对本次两份日志后，可在 %s 记录：\n' "$(cl_native_path "$triage_path")"
  echo "支持独立行、反引号、表格、列表（含编号）和引用。令牌末尾须为行尾、空白、竖线或反引号。"
  echo "$approval evidence=已核对首次和重跑日志"
  return 1
}

merge_result_gates() {
  local result install_exit typecheck_exit format_exit first_exit rerun_exit
  rerun_approval=none
  read -r install_exit typecheck_exit format_exit first_exit rerun_exit < <(
    merge_tx results install_exit typecheck_exit format_exit test_exit rerun_exit
  )
  for result in "$install_exit" "$typecheck_exit" "$format_exit"; do
    case "$result" in 0|skipped) ;; *) blocked=1 ;; esac
  done
  if [[ "$first_exit" = missing ]]; then
    blocked=1
  elif [[ "$first_exit" != 0 && "$first_exit" != skipped ]]; then
    if [[ "$rerun_exit" != 0 ]]; then
      blocked=1
    elif merge_rerun_approval; then
      rerun_approval=ok
    else
      rerun_approval=missing
    fi
  fi
}

merge_counts() {
  cl_py - "$(cl_native_path "$1")" "$2" <<'PY'
from pathlib import Path
import re
import sys

path, code = sys.argv[1:]
if int(code) == 0:
    print(0)
    sys.exit()
text = re.sub(r"\x1b\[[0-9;]*m", "", Path(path).read_text(encoding="utf-8", errors="replace"))
vitest = re.findall(r"(?m)^\s*Tests:\s+([^\n]+)|^\s*Tests\s+([0-9][^\n]+)", text)
pytest = re.findall(r"(?m)^=+[^\n]*?\b(\d+) failed\b[^\n]*=+\s*$", text)
cargo = re.findall(r"(?m)^test result: [^\n]*?\b(\d+) failed\b", text)
go = re.findall(r"(?m)^\s*--- FAIL: ", text)
structured = [int(n) for group in vitest for n in re.findall(r"\b(\d+) failed\b", "".join(group))]
counts = [sum(structured), sum(map(int, pytest)), sum(map(int, cargo)), len(go)]
print(max(counts) or "unknown")
PY
}

merge_step() {
  local name="$1" command="$2" code part failures record=
  code="$(merge_tx get "${name}_exit")"
  if [[ -z "$code" ]]; then
    if [[ -z "$command" ]]; then
      code=skipped
    else
      if [[ "$name" = test || "$name" = rerun ]]; then
        record="$(merge_tx record-id)"
        part="$log.$name.$record"
      else
        part="$log.$name"
      fi
      printf '\n===== %s 完整日志 %s =====\n' "$name" "$part" >>"$log"
      code=0
      merge_tx set active_step "$name"
      if [[ "$name" = test || "$name" = rerun ]]; then
        bash "$merge_scripts/lock.sh" run full-suite --wait 3600 -- bash -c "$command" >"$part" 2>&1 || code=$?
      else
        bash -c "$command" >"$part" 2>&1 || code=$?
      fi
      cat "$part" >>"$log"
      merge_check_content
    fi
    if [[ "$name" = test || "$name" = rerun ]]; then
      failures=skipped
      if [[ "$code" != skipped ]]; then failures="$(merge_counts "$part" "$code")"; fi
      merge_tx set "${name}_exit" "$code" "${name}_failures" "$failures" "${name}_record" "$record" active_step ""
    else
      merge_tx set "${name}_exit" "$code" active_step ""
    fi
  fi
  echo "$name=$code"
}

merge_check_content() {
  if ! merge_match_pending || ! git diff --quiet || [[ "$(git write-tree)" != "$candidate_tree" ]]; then
    merge_tx reset tree ""
    merge_error "验证期间待合入内容发生变化，已清除缓存检查结果，请核对后 --resume"
  fi
}

merge_start() {
  local ref json recovering="${2:-0}"
  branch="$1"
  ref="refs/heads/$branch"
  if [[ "$recovering" = 0 && -d "$(dirname "$merge_file")" ]]; then
    merge_describe_holder "$branch"
    blocked=1
    exit 75
  fi
  git show-ref --verify --quiet "$ref" || merge_error "找不到本地分支：$branch"
  main_branch="$(git symbolic-ref --quiet --short HEAD)" || merge_error "主工作区处于游离 HEAD"
  [[ "$main_branch" = "$CL_BASE_BRANCH" ]] || merge_error "主工作区必须位于基线分支 $CL_BASE_BRANCH（当前 $main_branch）"
  [[ "$main_branch" != "$branch" ]] || merge_error "不能合入主分支本身"
  [[ -z "$(merge_git_head)" && -z "$(git status --porcelain)" ]] ||
    merge_error "主工作区有未完成的合并或未提交的改动"
  main="$(git rev-parse HEAD)"
  wt="$(git worktree list --porcelain -z | cl_py -c '
import sys
w = ""
for rec in sys.stdin.buffer.read().decode("utf-8").split("\0"):
    if rec.startswith("worktree "): w = rec[9:]
    if rec == "branch " + sys.argv[1]: print(w); break
' "$ref")"
  if [[ -n "$wt" ]]; then wt="$(cl_shell_path "$wt")"; fi
  stage="$(merge_find_stage "$branch")"
  merge_gate
  [[ "$blocked" = 0 ]] || exit 1
  log="$CL_RUNS/merge-${branch//\//-}.log"
  mkdir -p "$CL_RUNS"
  json="$(merge_tx create "$branch" "$main_branch" "$main" "$wt" "$stage" "$log")"
  if [[ "$recovering" = 1 ]]; then
    merge_tx recover "$json"
  else
    bash "$merge_scripts/lock.sh" _reserve "$merge_lock" "$json" merge-verify.sh "$branch"
  fi
  : >"$log"
}

merge_verify() {
  local first_exit
  merge_load
  [[ -z "$finish" ]] || merge_error "事务已进入收尾，请重试 merge-finish.sh $finish"
  merge_match_main || merge_error "主工作区 HEAD 与事务记录不符"

  if [[ -z "$target" ]]; then
    [[ -z "$(merge_git_head)" && -z "$(git status --porcelain)" ]] ||
      merge_error "主工作区有事务外的改动"
    merge_gate
    if [[ "$blocked" = 1 ]]; then
      merge_mark abort "$prior_phase"
      merge_clear
      exit 1
    fi
    if [[ -n "$stage" ]]; then
      if [[ -z "$prior_phase" ]]; then
        prior_phase="$(cl_state_get "$stage" phase | cl_py -c 'import json, sys; print(json.load(sys.stdin))')"
        merge_tx set prior_phase "$prior_phase"
      fi
      if ! merge_mark start; then merge_clear; exit 1; fi
    fi
    if [[ -n "$wt" ]]; then
      [[ "$(git -C "$wt" symbolic-ref --quiet --short HEAD)" = "$branch" ]] ||
        merge_error "分支工作区已切换，请核对事务"
      if [[ -n "$(git -C "$wt" status --porcelain)" ]]; then
        if ! { git -C "$wt" add -A &&
               git -C "$wt" ${CL_GIT_ID[@]+"${CL_GIT_ID[@]}"} commit -qm "wip: $branch"; }; then
          merge_mark abort "$prior_phase"
          merge_clear
          merge_error "WIP 提交失败，合入已中止"
        fi
      fi
    fi
    target="$(git rev-parse --verify "refs/heads/$branch^{commit}")"
    if git merge-base --is-ancestor "$target" "$main"; then
      merge_mark abort "$prior_phase"
      merge_clear
      merge_error "目标提交已包含在主分支中"
    fi
    merge_tx set target "$target"
  fi
  if [[ -z "$(merge_git_head)" ]]; then
    [[ -z "$verified_tree" && -z "$(git status --porcelain)" ]] ||
      merge_error "事务的合并状态已消失或主工作区存在改动，请核对 Git"
    if git ${CL_GIT_ID[@]+"${CL_GIT_ID[@]}"} merge --no-ff --no-commit "$target"; then
      merge_tx observe clean
    else
      if merge_match_pending; then
        merge_tx observe conflict
        if [[ -n "$(git ls-files -u)" ]]; then merge_conflict_guidance; fi
      fi
      merge_error "合并未完成，请核对 Git 输出"
    fi
  fi
  merge_match_pending || merge_error "MERGE_HEAD 与待合入提交不符"
  merge_observe_pending
  if [[ -n "$(git ls-files -u)" ]]; then
    merge_conflict_guidance
    merge_error "还有未解决的合并冲突"
  fi
  if ! git diff --quiet; then
    merge_tx reset tree ""
    merge_error "主工作区有未暂存的改动，已清除缓存检查结果，请核对后 --resume"
  fi
  candidate_tree="$(git write-tree)"
  if [[ "$candidate_tree" != "$verified_tree" || -n "$(merge_tx get active_step)" ]]; then
    merge_tx reset tree "$candidate_tree"
    if [[ -n "$verified_tree" ]]; then
      printf '\n===== 继续验证新的合并树 %s =====\n' "$candidate_tree" >>"$log"
    fi
  fi
  merge_step install "$CL_INSTALL"
  merge_step typecheck "$CL_TYPECHECK"
  merge_step format "$CL_FORMAT"
  merge_step test "$CL_TEST"
  first_exit="$(merge_tx get test_exit)"
  if [[ "$first_exit" != 0 && "$first_exit" != skipped ]]; then
    merge_step rerun "$CL_RERUN"
  else
    merge_step rerun ""
  fi
  first_failures="$(merge_tx get test_failures)"
  rerun_failures="$(merge_tx get rerun_failures)"
  echo "验证日志：$log"
  merge_check_content
  merge_gate
  merge_inspect_result
  merge_result_gates
  if [[ "$blocked" != 0 || "$needs_delta_review" != 0 ]]; then
    printf '请用 merge-finish.sh abort %q 结束事务\n' "$branch"
    return 1
  fi
  if [[ "$rerun_approval" = missing ]]; then
    echo "记录本次重跑批准后再用 merge-finish.sh commit 提交"
  else
    echo "请用 merge-finish.sh commit 或 abort 结束事务"
  fi
}

merge_describe_holder() {
  local expected="${1:-}" holder_stage= holder_branch=
  if [[ -f "$merge_file" ]]; then
    holder_branch="$(merge_tx get branch 2>/dev/null)" || holder_branch=
    holder_stage="$(merge_tx get stage 2>/dev/null)" || holder_stage=
  elif [[ -d "$(dirname "$merge_file")" ]]; then
    holder_branch="$(merge_tx owner branch 2>/dev/null)" || holder_branch=
    holder_stage="$(merge_tx owner stage 2>/dev/null)" || holder_stage=
  fi
  if [[ -n "$holder_branch" ]]; then
    printf '当前合入事务由分支 %s（阶段 %s）持有\n' "$holder_branch" "${holder_stage:--}" >&2
    if [[ -n "$expected" && "$expected" != "$holder_branch" ]]; then
      echo "这是另一阶段的事务，请等待" >&2
    else
      echo "请用 --resume 或 merge-finish.sh 处理当前事务" >&2
    fi
  else
    echo "另一项合入操作正在进行，请等待" >&2
  fi
}

merge_require_branch() {
  if [[ -n "${1:-}" && "$1" != "$branch" ]]; then
    merge_describe_holder "$1"
    merge_error "拒绝操作分支不匹配的合入事务"
  fi
}

merge_wait_remaining() {
  cl_py -c 'import sys, time
print(f"{max(0, float(sys.argv[1]) - time.monotonic()):.3f}")' "$1"
}

merge_txn_for_branch() {
  local expected="$1" holder
  if [[ -f "$merge_file" ]]; then
    holder="$(merge_tx get branch 2>/dev/null)" || holder=
  else
    holder="$(merge_tx owner branch 2>/dev/null)" || holder=
  fi
  if [[ -n "$holder" && ( -z "$expected" || "$holder" = "$expected" ) ]]; then
    printf '1\n'
  else
    printf '0\n'
  fi
}

merge_verify_summary() {
  local code="$1" expected="$2"
  if [[ "$code" != 0 && "$needs_delta_review" = 0 ]]; then blocked=1; fi
  cl_summary "first_failures=$first_failures" "rerun_failures=$rerun_failures" \
    "needs_delta_review=$needs_delta_review" "merge_differs=$merge_differs" "blocked=$blocked" \
    "rerun_approval=$rerun_approval" "txn=$(merge_txn_for_branch "$expected")"
}

merge_verify_main() {
  set -euo pipefail
  merge_setup
  if [[ "${1:-}" = _locked && "${CL_LOCK_ACTIVE:-}" = "$merge_lock-operation" ]]; then
    shift
    first_failures=skipped rerun_failures=skipped needs_delta_review=0 merge_differs=0 blocked=0
    pending_addenda=0 open_disputes=0 rerun_approval=none
    summary_branch="$1"
    if [[ "$1" = --resume ]]; then summary_branch="${2:-}"; fi
    trap 'merge_verify_summary "$?" "$summary_branch"' EXIT
    if [[ "$1" = --resume ]]; then
      if [[ ! -f "$merge_file" && -d "$(dirname "$merge_file")" ]]; then
        branch="$(merge_tx local-owner branch)"
        [[ -n "$branch" ]] || merge_error "没有可核对分支的事务记录"
        merge_require_branch "${2:-}"
        if [[ -n "$(merge_git_head)" ]]; then merge_missing_journal; fi
        merge_start "$branch" 1
      fi
      merge_load
      merge_require_branch "${2:-}"
    else
      merge_start "$1"
    fi
    merge_verify
  else
    local code=0 wait=0 deadline remaining expected= resume=0 argument
    local usage="用法：merge-verify.sh [--wait <秒>] <branch> | --resume [<branch>]"
    while [[ "$#" -gt 0 ]]; do
      argument="$1"; shift
      case "$argument" in
        --wait)
          [[ "$#" -gt 0 && "$1" =~ ^[0-9]+([.][0-9]+)?$ ]] || merge_error "$usage"
          wait="$1"; shift
          ;;
        --resume) [[ "$resume" = 0 ]] || merge_error "$usage"; resume=1 ;;
        -*) merge_error "$usage" ;;
        *) [[ -z "$expected" && -n "$argument" ]] || merge_error "$usage"; expected="$argument" ;;
      esac
    done
    [[ "$resume" = 1 || -n "$expected" ]] || merge_error "$usage"
    deadline="$(cl_py -c 'import sys, time; print(time.monotonic() + float(sys.argv[1]))' "$wait")"
    local call=("$expected")
    if [[ "$resume" = 1 ]]; then call=(--resume "$expected"); fi
    while :; do
      remaining="$(merge_wait_remaining "$deadline")"
      code=0
      if [[ "$resume" = 0 && "$remaining" != 0.000 && -d "$(dirname "$merge_file")" ]]; then
        merge_describe_holder "$expected"
        # 等待事务时不能持有操作锁，否则当前阶段无法结束其事务。
        bash "$merge_scripts/lock.sh" _wait "$merge_lock" "$remaining" || { code=$?; break; }
        remaining="$(merge_wait_remaining "$deadline")"
      fi
      bash "$merge_scripts/lock.sh" _run "$merge_lock-operation" --wait "$remaining" -- \
        bash "$merge_scripts/merge-verify.sh" _locked "${call[@]}" || code=$?
      [[ "$code" = 75 ]] || break
      [[ "$resume" = 0 && "$(merge_wait_remaining "$deadline")" != 0.000 ]] || break
    done
    if [[ "$code" = 75 ]]; then
      merge_describe_holder "$expected"
      cl_summary first_failures=skipped rerun_failures=skipped needs_delta_review=0 merge_differs=0 \
        blocked=1 rerun_approval=none "txn=$(merge_txn_for_branch "$expected")"
    fi
    exit "$code"
  fi
}

if [[ "${BASH_SOURCE[0]}" = "$0" ]]; then
  merge_verify_main "$@"
fi
