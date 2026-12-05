#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T09 固定补审范围、开放争议及审查失败恢复\n'
test_repo

test_stage review
wt="$CODEX_LEAD_WT_ROOT/review"
printf 'first\n' >"$wt/base.txt"
prior="$(cl snapshot review 2>/dev/null)"
for option in --since --base; do
  if cl codex-review review-cr1 "$wt" "$option" "$prior"; then
    echo "接受了尚未审查的快照：$option" >&2
    exit 1
  fi
done
[[ ! -f "$TEST_FAKE_CODEX_CAPTURE" ]]
assert_eq '""' "$(cl state get review reviewed_commit 2>/dev/null)"
assert_eq '[]' "$(cl state get review reviews 2>/dev/null)"

export TEST_FAKE_CODEX_REPORT=$'### Findings\n- **[严重度：major] 一条意见**\n- **[severity: minor] Another finding**'
assert_contains "$(cl codex-review review-cr1 "$wt")" 'findings=2'
assert_eq "\"$prior\"" "$(cl state get review reviewed_commit 2>/dev/null)"
assert_contains "$(cl state get review reviews 2>/dev/null)" "\"reviewed_commit\": \"$prior\""
if grep -Eq '<DISPUTES>|^## Disputes assigned to you$' "$TEST_FAKE_CODEX_CAPTURE"; then
  echo '无争议审查的提示中包含争议输入' >&2
  exit 1
fi

printf 'second\n' >"$wt/base.txt"
printf '只看安装变更\n' >"$TEST_TMP/focus.md"
cat >"$TEST_TMP/triage.md" <<'TRIAGE'
### D-review-01 安装路径
- 复核者：Codex
- 状态：open
- 证据：名为「项目 A」的目录
TRIAGE

out="$(cl codex-review review-cr2 "$wt" --base main --since "$prior" \
  --focus "$TEST_TMP/focus.md" --triage "$TEST_TMP/triage.md")"
latest="$(cl snapshot review 2>/dev/null)"
assert_contains "$out" "base=$prior reviewed_commit=$latest"
assert_eq "\"$latest\"" "$(cl state get review reviewed_commit 2>/dev/null)"
prompt="$(cat "$TEST_FAKE_CODEX_CAPTURE")"
assert_contains "$prompt" "git diff $prior $latest --"
assert_contains "$prompt" $'## Extra focus from the lead\n只看安装变更'
assert_contains "$prompt" "## Disputes assigned to you"
assert_contains "$prompt" "$(cat "$TEST_TMP/triage.md")"
assert_contains "$prompt" $'### Disputes\nOnly if disputes were assigned'
if grep -Eq '<DISPUTES>|<FOCUS>|git status --porcelain' "$TEST_FAKE_CODEX_CAPTURE"; then
  echo '审查提示中包含未替换的占位符或未固定的 Git 范围' >&2
  exit 1
fi
[[ -f "$TEST_RUNS/review/reviews/cr2-codex.md" ]]
[[ -f "$TEST_RUNS/review/logs/review-cr2.session" ]]

printf 'third\n' >"$wt/base.txt"
failed="$(cl snapshot review 2>/dev/null)"
export TEST_FAKE_CODEX_EXIT=7
code=0
cl codex-review review-cr3 review --since "$latest" || code="$?"
assert_eq 7 "$code"
assert_eq "\"$latest\"" "$(cl state get review reviewed_commit 2>/dev/null)"
export TEST_FAKE_CODEX_EXIT=0
if cl codex-review review-cr3 review --since "$failed"; then
  echo '失败审查的快照被用作补审基线' >&2
  exit 1
fi

cl codex-review review-cr3 review --base main
[[ -f "$TEST_RUNS/review-cr3.md" ]]
[[ -f "$TEST_RUNS/review-cr3.session" ]]
[[ -f "$TEST_RUNS/review/reviews/cr3-codex.md" ]]
