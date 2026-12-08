#!/usr/bin/env bash
# 用法：doc-review.sh <run-name> <kind> <文档路径> [--related "<路径>,<路径>"] [--disputes <文件>] [--lang <语言>]
#   kind：requirements | design | plan | acceptance
#   --disputes：只放交给 Codex 复核、尚未回应的 open 争议（由主控从 triage 中摘出）
# 让全新的 Codex 会话只读审查主控写的文档。报告写到 <runs>/docs/<run-name>.md，只有本次运行成功且报告非空才发布。
# 最后一行：exit=… kind=… session=… findings=… tokens=… guard=… out=…
set -uo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"
[ $# -ge 3 ] || { echo "用法：doc-review.sh <run-name> <kind> <文档> [--related \"…\"] [--disputes <文件>] [--lang <语言>]" >&2; exit 1; }
name="$1"; kind="$2"; doc="$3"; shift 3
related=""; disputes=""; lang="$CL_REVIEW_LANG"
while [ $# -gt 0 ]; do
  case "$1" in
    --related) related="$2"; shift 2 ;;
    --disputes) disputes="$2"; shift 2 ;;
    --lang) lang="$2"; shift 2 ;;
    *) echo "unknown option $1" >&2; exit 1 ;;
  esac
done
case "$kind" in requirements|design|plan|acceptance) ;; *) echo "kind 必须是 requirements、design、plan 或 acceptance" >&2; exit 1 ;; esac
py="$(command -v python || command -v python3)"; [ -n "$py" ] || { echo "需要 python" >&2; exit 1; }

# 路径在调用目录解析成绝对路径（审查进程的工作目录是主仓库根目录）
abspath() { local p="$1"; [ -e "$p" ] || return 1; p="$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$p"; else printf '%s' "$p"; fi; }
doc_abs="$(abspath "$doc")" || { echo "document not found: $doc" >&2; exit 1; }
inputs=("$doc_abs"); related_abs=""
if [ -n "$related" ]; then
  IFS=',' read -r -a rel <<<"$related"
  for r in "${rel[@]}"; do
    r="$(printf '%s' "$r" | sed -e 's/^ *//' -e 's/ *$//')"; [ -n "$r" ] || continue
    ra="$(abspath "$r")" || { echo "related document not found: $r" >&2; exit 1; }
    inputs+=("$ra"); related_abs="${related_abs:+$related_abs, }\`$ra\`"
  done
fi
if [ -n "$disputes" ]; then [ -f "$disputes" ] || { echo "disputes file not found: $disputes" >&2; exit 1; }; fi

dir="$CL_RUNS/docs"; mkdir -p "$dir"
out="$dir/$name.md"
# 同名重跑：先把旧报告移开，这次失败就不会留下一份看似完成的报告
if [ -f "$out" ]; then mv -f "$out" "$out.prev-$(date +%Y%m%d%H%M%S)" || { echo "无法移开旧报告：$out" >&2; exit 1; }; fi
work="$(mktemp -d "${TMPDIR:-/tmp}/doc-review.XXXXXX")" || exit 1
trap 'rm -rf "$work"' EXIT
prompt="$work/prompt.md"; draft="$work/report.md"; log="$dir/$name.log"

KIND="$kind" DOC="$doc_abs" RELATED="${related_abs:-none}" LANG_OUT="$lang" \
DISPUTES="$( [ -n "$disputes" ] && { echo; echo "## Disputes assigned to you"; echo "Each entry below is an open dispute where you are the designated reviewer. Reply to each exactly once: agree, or disagree with evidence. Do not re-raise them as new findings."; cat "$disputes"; } )" \
"$py" - "$CL_SKILL_DIR/templates/doc-review.md" "$prompt" <<'PY' || { echo "生成审查提示失败，未启动 Codex" >&2; exit 1; }
import io, os, sys
s = io.open(sys.argv[1], encoding='utf-8').read()
for key, env in (('<KIND>', 'KIND'), ('<DOC>', 'DOC'), ('<RELATED>', 'RELATED'), ('<LANG>', 'LANG_OUT'), ('<DISPUTES>', 'DISPUTES')):
    s = s.replace(key, os.environ.get(env, ''))
io.open(sys.argv[2], 'w', encoding='utf-8', newline='').write(s)
PY
cp "$prompt" "$dir/$name.prompt.md"

# 只读检查：仓库状态 + 每份输入文档的内容（覆盖未跟踪的草稿）
state() {
  git -C "$CL_REPO" status --porcelain
  git -C "$CL_REPO" diff HEAD 2>/dev/null | git hash-object --stdin
  local f; for f in "${inputs[@]}"; do git hash-object "$f"; done
}
before="$(state)"
cl_split_args "$CL_CODEX_REVIEW_SANDBOX $CL_CODEX_REVIEW_ARGS"
cl_codex "doc-review-watch-$$" exec ${CL_ARGV[@]+"${CL_ARGV[@]}"} -C "$CL_REPO" -o "$draft" - <"$prompt" >"$log" 2>&1
code=$?
after="$(state)"
session="$(grep -a -m1 -oE 'session id: [0-9a-f-]+' "$log" | awk '{print $3}')"
guard="read-only-ok"
[ "$before" = "$after" ] || { guard="changed"; echo "WARNING: 审查期间仓库或输入文档被改动 — 检查：git -C \"$CL_REPO\" status，以及 ${inputs[*]}" >&2; }

count=0; published=""
if [ "$guard" = changed ]; then
  # 只读检查失败：不发布，草稿留作诊断
  [ -s "$draft" ] && cp "$draft" "$dir/$name.changed.md"
  code=4
  echo "只读检查失败，报告未发布（草稿：$dir/$name.changed.md）" >&2
elif [ $code -ne 0 ] || [ ! -s "$draft" ]; then
  [ $code -eq 0 ] && code=3
  echo "审查没有产生报告（exit=$code），未发布；日志：$log" >&2
elif mv -f "$draft" "$out" && [ -s "$out" ]; then
  published="$out"
  count="$(grep -cE '^\s*- \*\*\[(severity|严重度)' "$out" 2>/dev/null)"; count="${count:-0}"
  echo "review: $out"
else
  code=5
  echo "发布报告失败：$out" >&2
fi
tokens="$(cl_tokens "$log")"
[ -n "$session" ] && echo "$session" >"$dir/$name.session"
cl_summary "exit=$code" "kind=$kind" "session=${session:-none}" "findings=$count" \
  "tokens=$tokens" "guard=$guard" "out=${published:-none}"
exit $code
