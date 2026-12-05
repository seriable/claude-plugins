#!/usr/bin/env bash
# 用临时索引捕获工作树内容，真实索引和分支保持原样。
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

usage() { echo "用法：snapshot.sh <stage>" >&2; exit 1; }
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
