#!/usr/bin/env bash
# 用临时索引捕获工作树内容，真实索引和分支保持原样。
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

usage() { echo "用法：snapshot.sh <stage> | --worktree <dir> | --prune [<stage>]" >&2; exit 1; }

# 删除已合入阶段留下的快照引用（对象随后由 git gc 回收）。不带阶段名时处理所有已合入或已验收的阶段。
if [[ "${1:-}" = --prune ]]; then
  [[ "$#" -le 2 ]] || usage
  [[ -z "${2:-}" ]] || cl_stage_name "$2"
  MSYS2_ARG_CONV_EXCL='*' cl_py - "$(cl_native_path "$CL_RUNS")" "${2:-}" <<'PY'
import json
from pathlib import Path
import re
import subprocess
import sys

root, only = Path(sys.argv[1]), sys.argv[2]
paths = [root / only / "state.json"] if only else sorted(root.glob("*/state.json"))
pruned = stages = 0
for path in paths:
    if not path.is_file():
        sys.exit(f"阶段没有状态文件：{path.parent.name}")
    state = json.loads(path.read_text(encoding="utf-8"))
    if state.get("phase") not in ("merged", "accepted"):
        if only:
            sys.exit(f"阶段 {only} 还没有合入（phase={state.get('phase')}），保留它的快照")
        continue
    stages += 1
    shas = {state.get("reviewed_commit"), state.get("review_previous")}
    for run in state.get("runs", []):
        shas.update((run.get("pre"), run.get("post")))
    for review in state.get("reviews", []):
        shas.update((review.get("reviewed_commit"), review.get("base")))
    for key in ("from", "to"):
        shas.add((state.get("lead_patch") or {}).get(key))
    for sha in sorted(s for s in shas if isinstance(s, str) and re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", s)):
        ref = f"refs/codex-lead/snapshots/{sha}"
        if subprocess.call(["git", "show-ref", "--verify", "--quiet", ref]) == 0:
            subprocess.check_call(["git", "update-ref", "-d", ref])
            pruned += 1
print(f"stages={stages} pruned={pruned}")
PY
  exit
fi

case "$#" in
  1)
    cl_stage_name "$1"
    stored="$(cl_state_get "$1" worktree)"
    wt="$(cl_py -c 'import json, sys; print(json.loads(sys.argv[1]))' "$stored")"
    [[ -n "$wt" ]] || { echo "阶段没有工作树：$1" >&2; exit 1; }
    wt="$(cl_shell_path "$wt")"
    ;;
  2)
    [[ "$1" = --worktree ]] || usage
    wt="$(cl_shell_path "$2")"
    ;;
  *) usage ;;
esac

[[ -d "$wt" ]] || { echo "工作树不存在：$wt" >&2; exit 1; }
wt="$(git -C "$wt" rev-parse --show-toplevel)"
wt="$(cl_shell_path "$wt")"
head="$(git -C "$wt" rev-parse --verify HEAD)"
real_index="$(git -C "$wt" rev-parse --git-path index)"
real_index="$(cl_shell_path "$real_index")"
case "$real_index" in /*) ;; *) real_index="$wt/$real_index" ;; esac

temp="$(mktemp -d "$(cl_shell_path "${TMPDIR:-${TEMP:-/tmp}}")/codex-lead-index.XXXXXXXX")"
trap 'rm -f -- "$temp/index" "$temp/index.lock"; rmdir -- "$temp"' EXIT
export GIT_INDEX_FILE
GIT_INDEX_FILE="$(cl_native_path "$temp/index")"
if [[ -f "$real_index" ]]; then
  # Git uses the index mtime to detect working files with indistinguishable stat data.
  cp -p -- "$real_index" "$temp/index"
else
  git -C "$wt" read-tree "$head"
fi

git -C "$wt" add -A -- .
tree="$(git -C "$wt" write-tree)"
sha="$(
  GIT_AUTHOR_NAME=codex-lead GIT_AUTHOR_EMAIL=codex-lead@localhost \
  GIT_COMMITTER_NAME=codex-lead GIT_COMMITTER_EMAIL=codex-lead@localhost \
  GIT_AUTHOR_DATE=2000-01-01T00:00:00Z GIT_COMMITTER_DATE=2000-01-01T00:00:00Z \
    git -C "$wt" commit-tree "$tree" -p "$head" -m "codex-lead snapshot"
)"
# 保留日志引用及审查差异所需的对象，避免 git gc 回收。
ref="refs/codex-lead/snapshots/$sha"
if ! git -C "$wt" show-ref --verify --quiet "$ref"; then
  git -C "$wt" update-ref "$ref" "$sha"
fi
printf '%s\n' "$sha"
if [[ "$#" = 1 ]]; then cl_summary "sha=$sha" >&2; fi
