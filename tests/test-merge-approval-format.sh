#!/usr/bin/env bash
printf 'CL-T26 重跑批准识别同一行的精确令牌\n'
. "$(dirname "$0")/lib.sh"
test_repo

mkdir -p .claude/codex-lead
cat >.claude/codex-lead/config.env <<'CONFIG'
CL_TEST='printf "Tests 1 failed\n"; exit 1'
CL_RERUN='true'
CONFIG
git add .claude/codex-lead/config.env
git commit -qm config
test_stage formats
printf 'ready\n' >"$CODEX_LEAD_WT_ROOT/formats/base.txt"
cl state set formats reviewed_commit "\"$(cl snapshot formats)\""
triage="$TEST_RUNS/formats/triage.md"
output="$(cl merge-verify codex/formats)"
assert_contains "$output" "$(cl_native_path "$triage")"
assert_contains "$output" '反引号、表格、列表（含编号）和引用'
token="$(printf '%s\n' "$output" | sed -n 's/ evidence=.*$//; /^CL_RERUN: approved /p')"
[[ -n "$token" ]]

base="$(git rev-parse HEAD)"
for format in '%sx' '%s-old' '%s.old' '%s/old' '%s*old' '%s\*' '\*%s*' '**%s**'; do
  printf '%s\n' "${format//%s/$token}" >"$triage"
  assert_contains "$(cl merge-verify --resume)" 'rerun_approval=missing'
done
printf '\\*%s*\n' "$token" >"$triage"
if cl merge-finish commit 'stale approval' codex/formats; then
  echo "提交错误接受了带后缀的批准令牌" >&2
  exit 1
fi
assert_eq "$base" "$(git rev-parse HEAD)"

for format in '%s' '已审批 `%s`' '|批准|%s|' '- %s' '1. %s' '> %s'; do
  printf '%s\n' "${format//%s/$token}" >"$triage"
  assert_contains "$(cl merge-verify --resume)" 'rerun_approval=ok'
done
cl merge-finish commit 'approved in Markdown' codex/formats
