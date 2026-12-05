#!/usr/bin/env bash
printf 'CL-T16 独立阶段连续合入和钩子保持已验证候选\n'
. "$(dirname "$0")/lib.sh"
test_repo

stage_change() {
  local name="$1"
  test_stage "$name"
  printf '%s\n' "$name" >"$CODEX_LEAD_WT_ROOT/$name/$name.txt"
  cl state set "$name" reviewed_commit "\"$(cl snapshot "$name")\""
}

stage_change stage-one
stage_change stage-two
cl merge-verify codex/stage-one
cl merge-finish commit 'stage one'
assert_contains "$(cl merge-verify codex/stage-two)" 'needs_delta_review=0 merge_differs=1 blocked=0'

base="$(git rev-parse HEAD)"
hook="$(git rev-parse --git-path hooks/pre-commit)"
cat >"$hook" <<'HOOK'
#!/usr/bin/env bash
printf 'modified by hook\n' >stage-two.txt
git add stage-two.txt
HOOK
chmod +x "$hook"
status=0
output="$(cl merge-finish commit 'staging hook must block' 2>&1)" || status=$?
[[ "$status" != 0 ]]
assert_contains "$output" '主分支保持不变'
assert_eq "$base" "$(git rev-parse HEAD)"
assert_contains "$(cl lock status)" 'locks=1'
git rev-parse --verify MERGE_HEAD >/dev/null

cl merge-finish abort
rm -f -- "$hook"
assert_eq "$base" "$(git rev-parse HEAD)"
[[ ! -e stage-two.txt ]]
cl merge-verify codex/stage-two
cl merge-finish commit 'stage two'
assert_eq stage-one "$(cat stage-one.txt)"
assert_eq stage-two "$(cat stage-two.txt)"
assert_eq "\"$(git rev-parse HEAD)\"" "$(cl state get stage-two merged_commit)"
