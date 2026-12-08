#!/usr/bin/env bash
# 从固定快照审查阶段的改动；每次启动全新的 Codex 会话。
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

usage() {
  echo '用法：codex-review.sh <run-name> <worktree> [--base <ref>] [--brief <file>] [--docs "…"] [--focus <file>] [--lang <语言>] [--triage <file>] [--since <sha>]' >&2
  exit 1
}

[[ "$#" -ge 2 ]] || usage
name="$1"
wt="$(cl_worktree_path "$2")"
shift 2
base= brief= docs= focus= triage= since= lang="$CL_REVIEW_LANG"
while [[ "$#" -gt 0 ]]; do
  [[ "$#" -ge 2 ]] || usage
  case "$1" in
    --base) base="$2" ;;
    --brief) brief="$2" ;;
    --docs) docs="$2" ;;
    --focus) focus="$2" ;;
    --lang) lang="$2" ;;
    --triage) triage="$2" ;;
    --since) [[ -n "$2" ]] || usage; since="$2" ;;
    *) usage ;;
  esac
  shift 2
done

cl_stage_name "$name"
[[ -d "$wt" ]] || { echo "工作树不存在：$wt" >&2; exit 1; }
wt="$(cd "$wt" && pwd -P)"
if stage="$(cl_resolve_stage "$name" "$wt")"; then
  :
else
  # 只有明确未匹配时才按旧布局处理，其他错误需要保留。
  [[ "$?" = 1 ]] || exit 1
  stage=
fi

mkdir -p "$CL_RUNS"
prefix="$CL_RUNS/$name"
out="$prefix.md"
if [[ -n "$stage" ]]; then
  sd="$CL_RUNS/$stage"
  mkdir -p "$sd/reviews" "$sd/logs"
  prefix="$sd/logs/$name"
  review="${name#"$stage"-}"
  if [[ "$name" = "$stage" ]]; then
    round="$(cl_state_get "$stage" round)"
    review="cr$((round > 0 ? round : 1))"
  fi
  out="$sd/reviews/$review-codex.md"
  if [[ -z "$brief" && -f "$sd/brief.md" ]]; then brief="$sd/brief.md"; fi
fi
prompt="$prefix.prompt.md"
log="$prefix.log"
session_file="$prefix.session"

for file in "$brief" "$focus" "$triage"; do
  [[ -z "$file" || -f "$file" ]] || { echo "文件不存在：$file" >&2; exit 1; }
done
if [[ -z "$brief" && -f "$CL_RUNS/$name.md" && "$name" = "$stage" ]]; then brief="$CL_RUNS/$name.md"; fi
if [[ -n "$brief" ]]; then
  brief="$(cd "$(dirname "$brief")" && pwd -P)/$(basename "$brief")"
fi
review_base_registered() {
  local reviews
  reviews="$(cl_state_get "$stage" reviews)" || return 1
  cl_py -c '
import json, sys
sys.exit(not any(entry["reviewed_commit"] == sys.argv[1] for entry in json.load(sys.stdin)))
' "$1" <<<"$reviews"
}

if [[ -n "$since" ]]; then
  if [[ -z "$stage" || ! "$since" =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; then
    echo "--since 需要当前阶段已成功审查的完整快照 SHA" >&2
    exit 1
  fi
  if ! review_base_registered "$since"; then
    echo "--since 指定的快照尚未在阶段 $stage 成功审查：$since" >&2
    exit 1
  fi
  base="$(git -C "$wt" rev-parse --verify --end-of-options "$since^{commit}")"
elif [[ -z "$base" ]]; then
  base="$(git -C "$wt" merge-base HEAD "$CL_BASE_BRANCH")"
else
  base="$(git -C "$wt" rev-parse --verify --end-of-options "$base^{commit}")"
  if [[ -n "$stage" ]]; then
    fork="$(git -C "$wt" merge-base HEAD "$CL_BASE_BRANCH")"
    if [[ "$base" != "$fork" ]] && ! review_base_registered "$base"; then
      echo "--base 需要当前阶段的分叉点或已成功审查的快照：$base" >&2
      exit 1
    fi
  fi
fi

snapshot_script="$CL_SKILL_DIR/scripts/snapshot.sh"
snapshot="$(bash "$snapshot_script" --worktree "$wt")"
lock_script="$CL_SKILL_DIR/scripts/lock.sh"
escaped_lock="${lock_script//\'/\'\\\'\'}"
MSYS2_ARG_CONV_EXCL='*' cl_py - "$(cl_native_path "$CL_SKILL_DIR/templates/codex-review.md")" "$(cl_native_path "$prompt")" \
  "$base" "$snapshot" "${brief:+$(cl_native_path "$brief")}" "$docs" "$lang" \
  "${focus:+$(cl_native_path "$focus")}" "${triage:+$(cl_native_path "$triage")}" "$escaped_lock" "$CL_REVIEW_FORMAT" <<'PY'
from pathlib import Path
import re
import sys

template, prompt, base, snapshot, brief, docs, language, focus, triage, lock, review_format = sys.argv[1:]
text = Path(template).read_text(encoding="utf-8")
focus_section = ""
if focus:
    focus_section = "\n## Extra focus from the lead\n" + Path(focus).read_text(encoding="utf-8-sig")
disputes_section = ""
if triage:
    assigned = Path(triage).read_text(encoding="utf-8-sig").strip()
    if assigned:
        disputes_section = (
            "\n## Disputes assigned to you\n"
            "Respond to every assigned open dispute exactly once. "
            "Agree, or disagree with evidence. Do not re-raise them as new findings.\n\n"
            + assigned + "\n"
        )

sections = {
    "<BASE_REF>": base,
    "<SNAPSHOT_REF>": snapshot,
    "<BRIEF>": f"the brief at `{brief}` (read it first)" if brief else "(not given)",
    "<DOCS>": docs or "see the brief",
    "<LANG>": language,
    "<LOCK>": lock,
    "<FOCUS>": focus_section,
    "<DISPUTES>": disputes_section,
    "<FORMAT>": ("Your final answer must be the JSON object required by the output schema. Put the content "
                 "described below into its fields instead of writing Markdown; use empty arrays for sections "
                 "with nothing to report.\n") if review_format == "json" else "",
}
text = re.sub("|".join(map(re.escape, sections)), lambda match: sections[match[0]], text)
with Path(prompt).open("w", encoding="utf-8", newline="\n") as handle:
    handle.write(text)
PY

checkout_fingerprint() {
  git -C "$1" rev-parse --verify HEAD &&
  git --no-optional-locks -C "$1" status --porcelain &&
  git -C "$1" diff --no-ext-diff --binary HEAD -- | git -C "$1" hash-object --stdin
}

wt_before="$(checkout_fingerprint "$wt")"
main_before="$(checkout_fingerprint "$CL_REPO")"
draft="$(mktemp "$out.tmp.XXXXXXXX")"
trap 'rm -f -- "$draft"' EXIT
if [[ -n "$stage" ]]; then
  attempt="$(cl_py -c 'import uuid; print(uuid.uuid4())')"
  cl_state_op review-start "$stage" "$snapshot" "$attempt"
fi

code=0
cl_split_args "$CL_CODEX_REVIEW_SANDBOX $CL_CODEX_REVIEW_ARGS"
review_args=(${CL_ARGV[@]+"${CL_ARGV[@]}"})
if [[ "$CL_REVIEW_FORMAT" = json ]]; then
  review_args+=(--output-schema "$(cl_native_path "$CL_SKILL_DIR/templates/review-schema.json")")
fi
(cd "$wt" && cl_codex "review-watch-$$" exec ${review_args[@]+"${review_args[@]}"} -C "$wt" -o "$draft" -) <"$prompt" >"$log" 2>&1 || code="$?"
tokens="$(cl_tokens "$log")"
session="$(awk '/session id: [0-9a-f-]+/ {print $NF; exit}' "$log")"
if [[ -n "$session" ]]; then printf '%s\n' "$session" >"$session_file"
else rm -f -- "$session_file"
fi

changed=0
if ! after="$(bash "$snapshot_script" --worktree "$wt")" ||
   ! wt_after="$(checkout_fingerprint "$wt")" ||
   [[ "$snapshot" != "$after" || "$wt_before" != "$wt_after" ]]; then
  echo "警告：审查期间工作树发生变化或无法复查" >&2
  changed=1
fi
if ! main_after="$(checkout_fingerprint "$CL_REPO")" || [[ "$main_before" != "$main_after" ]]; then
  echo "警告：审查期间主工作区发生变化或无法复查" >&2
  changed=1
fi

# 结构化的草稿保存为 JSON 并渲染成 Markdown；不是 JSON 就按原样发布。
report=0 count=0 format=
if [[ -s "$draft" ]]; then
  published="$(cl_py "$(cl_native_path "$CL_SKILL_DIR/scripts/review-render.py")" publish \
    "$(cl_native_path "$draft")" "$(cl_native_path "$out")" "$(cl_native_path "${out%.md}.json")")"
  read -r count format <<<"$published"
  report=1
fi
if [[ -n "$stage" ]]; then
  cl_state_op review-end "$stage" "$attempt" "$code" "$changed" "$report" "$name" "$snapshot" "$base" "$tokens"
fi

if [[ -n "$stage" && "$name" != "$stage" && -z "$since" && -z "$triage" ]]; then
  # 兼容旧工作流读取扁平报告和日志的路径。
  if [[ "$report" = 1 ]]; then cp -- "$out" "$CL_RUNS/$name.md"; fi
  cp -- "$prompt" "$CL_RUNS/$name.prompt.md"
  cp -- "$log" "$CL_RUNS/$name.log"
  if [[ -n "$session" ]]; then cp -- "$session_file" "$CL_RUNS/$name.session"
  else rm -f -- "$CL_RUNS/$name.session"
  fi
fi

if [[ "$report" = 1 ]]; then
  echo "审查报告：$out"
  if [[ "$format" = json ]]; then echo "结构化报告：${out%.md}.json（triage 表格初稿：triage-rows.sh）"; fi
fi
cl_summary "exit=$code" "session=$session" "base=$base" "reviewed_commit=$snapshot" "findings=$count" "changed=$changed" "report=$report" "tokens=$tokens" "format=${format:-none}"
if [[ "$code" != 0 ]]; then exit "$code"; fi
[[ "$changed" = 0 && "$report" = 1 ]]
