#!/usr/bin/env bash
printf 'CL-T24 合入提交运行 commit-msg 钩子\n'
. "$(dirname "$0")/lib.sh"
test_repo

test_stage hook
printf 'ready\n' >"$CODEX_LEAD_WT_ROOT/hook/base.txt"
cl state set hook reviewed_commit "\"$(cl snapshot hook)\""
cl merge-verify codex/hook
base="$(git rev-parse HEAD)"
target="$(git rev-parse MERGE_HEAD)"
tree="$(git write-tree)"

export TEST_MSG_CAPTURE="$TEST_TMP/hook message"
export TEST_MSG_REJECT=1
hook="$(git rev-parse --git-path hooks/commit-msg)"
cat >"$hook" <<'HOOK'
#!/usr/bin/env bash
set -eu
cat "$1" >"$TEST_MSG_CAPTURE"
if [ "$TEST_MSG_REJECT" = 1 ]; then exit 1; fi
printf 'normalized by commit-msg\n' >"$1"
HOOK
chmod +x "$hook"
code=0
output="$(cl merge-finish commit 'rejected commit message' codex/hook 2>&1)" || code=$?
[[ "$code" != 0 ]]
assert_contains "$output" 'commit-msg 钩子失败'
assert_eq 'rejected commit message' "$(cat "$TEST_MSG_CAPTURE")"
assert_eq "$base" "$(git rev-parse HEAD)"
assert_eq "$target" "$(git rev-parse MERGE_HEAD)"
assert_eq "$tree" "$(git write-tree)"

TEST_MSG_REJECT=0
cl merge-finish commit 'accepted commit message' codex/hook
assert_eq 'accepted commit message' "$(cat "$TEST_MSG_CAPTURE")"
assert_eq 'normalized by commit-msg' "$(git log -1 --format=%s)"
assert_eq "$tree" "$(git rev-parse 'HEAD^{tree}')"
