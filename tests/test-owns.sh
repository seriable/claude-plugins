#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T05 May modify 解析与文件归属\n'
test_repo
test_stage stage
brief="$TEST_TMP/任务 中文.md"
cat >"$brief" <<'BRIEF'
# 任务

## Scope rules
- May modify: `中文 目录/**`, `src/*.sh`, and `docs/allowed.md`
- Must not modify: `secret.txt`

## Tests
- `other.txt`
BRIEF
cl brief stage "$brief"
assert_eq '["中文 目录/**", "src/*.sh", "docs/allowed.md"]' "$(cl state get stage owns)"
cmp "$brief" "$TEST_RUNS/stage/brief.md"

wt="$CODEX_LEAD_WT_ROOT/stage"
mkdir -p "$wt/中文 目录/子目录" "$wt/src/deep" "$wt/docs"
printf 'allowed\n' >"$wt/中文 目录/file.txt"
printf 'allowed\n' >"$wt/中文 目录/子目录/file.txt"
printf 'allowed\n' >"$wt/src/file.sh"
printf 'allowed\n' >"$wt/docs/allowed.md"
printf 'outside\n' >"$wt/src/deep/file.sh"
printf 'outside\n' >"$wt/另外 文件.txt"
rm -- "$wt/base.txt"
git -C "$wt" add -- '另外 文件.txt'
output="$(cl owns-check stage)"
assert_contains "$output" 'out_of_scope=3'
assert_contains "$output" $'base.txt\nsrc/deep/file.sh\n另外 文件.txt'
triage="$TEST_RUNS/stage/triage.md"
assert_contains "$(cat "$triage")" '"另外 文件.txt"'
before="$(cat "$triage")"
cl owns-check stage
assert_eq "$before" "$(cat "$triage")"

cat >"$brief" <<'BRIEF'
## May modify

- `含 空格目录/**`
- path/to/file.txt

## Must not modify
- ignored
BRIEF
cl brief stage "$brief"
assert_eq '["含 空格目录/**", "path/to/file.txt"]' "$(cl state get stage owns)"
