#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T08 工作树索引、旧参数与快照隔离\n'
test_repo

cl new-worktree codex/snapshot "目录 snapshot" --stage snapshot --feature "功能 demo" --depends prereq,second
wt="$CODEX_LEAD_WT_ROOT/目录 snapshot"
assert_eq '"drafted"' "$(cl state get snapshot phase 2>/dev/null)"
assert_eq '"功能 demo"' "$(cl state get snapshot feature 2>/dev/null)"
assert_eq '["prereq", "second"]' "$(cl state get snapshot depends 2>/dev/null)"
assert_eq "$(cl_json "$(cl_native_path "$wt")")" "$(cl state get snapshot worktree 2>/dev/null)"

printf 'staged\n' >"$wt/base.txt"
git -C "$wt" add base.txt
printf 'working tree\n' >"$wt/base.txt"
printf 'new\n' >"$wt/新 file.txt"
head="$(git -C "$wt" rev-parse HEAD)"
index="$(cl_shell_path "$(git -C "$wt" rev-parse --git-path index)")"
case "$index" in /*) ;; *) index="$wt/$index" ;; esac
cp -- "$index" "$TEST_TMP/index.before"
sha="$(cl snapshot snapshot 2>/dev/null)"
assert_eq "$sha" "$(cl snapshot --worktree "$wt")"
assert_eq "$head" "$(git -C "$wt" rev-parse HEAD)"
assert_eq "$head" "$(git -C "$wt" rev-parse refs/heads/codex/snapshot)"
cmp "$TEST_TMP/index.before" "$index"
assert_eq staged "$(git -C "$wt" show :base.txt)"
assert_eq "working tree" "$(git -C "$wt" show "$sha:base.txt")"
assert_eq new "$(git -C "$wt" show "$sha:新 file.txt")"

cl new-worktree codex/old-old "nested/old old"
[[ -d "$CODEX_LEAD_WT_ROOT/nested/old old" ]]
cl new-worktree codex/old old
assert_eq '"drafted"' "$(cl state get old phase 2>/dev/null)"
