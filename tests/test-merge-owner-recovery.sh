#!/usr/bin/env bash
printf 'CL-T25 合入日志写入前可按锁持有分支撤销或继续\n'
. "$(dirname "$0")/lib.sh"
test_repo

test_stage owner
printf 'ready\n' >"$CODEX_LEAD_WT_ROOT/owner/base.txt"
cl state set owner reviewed_commit "\"$(cl snapshot owner)\""
cl merge-verify codex/owner
journal="$(find "$CODEX_LEAD_HOME/locks" -name transaction.json)"
lock="$(dirname "$journal")"
saved="$TEST_TMP/owner.json"
cp -- "$lock/owner.json" "$saved"
cl merge-finish abort codex/owner

# 丢失日志时 Git 仍可能保留待提交的合并。
base="$(git rev-parse HEAD)"
cl merge-verify codex/owner
rm -- "$journal"
pending="$(git rev-parse MERGE_HEAD)"
for action in resume commit wrong-abort unnamed-abort; do
  code=0
  case "$action" in
    resume) output="$(cl merge-verify --resume codex/owner 2>&1)" || code=$? ;;
    commit) output="$(cl merge-finish commit 'must fail' codex/owner 2>&1)" || code=$? ;;
    wrong-abort) output="$(cl merge-finish abort codex/other 2>&1)" || code=$? ;;
    unnamed-abort) output="$(cl merge-finish abort 2>&1)" || code=$? ;;
  esac
  [[ "$code" != 0 ]]
  if [[ "$action" = wrong-abort ]]; then
    assert_contains "$output" '拒绝操作分支不匹配'
  else
    assert_contains "$output" 'MERGE_HEAD，但缺少 transaction.json'
    assert_contains "$output" 'merge-finish.sh abort codex/owner'
  fi
  assert_eq "$base" "$(git rev-parse HEAD)"
  assert_eq "$pending" "$(git rev-parse MERGE_HEAD)"
  [[ -f "$lock/owner.json" && ! -f "$journal" ]]
done
cl merge-finish abort codex/owner
assert_eq "$base" "$(git rev-parse HEAD)"
assert_eq '"review"' "$(cl state get owner phase)"
if git rev-parse --verify -q MERGE_HEAD; then exit 1; fi
[[ ! -d "$lock" ]]

# 模拟 mkdir 和 owner.json 写入成功后，在写入事务日志之前中断。
mkdir -p "$lock"
cp -- "$saved" "$lock/owner.json"
for action in abort resume; do
  code=0
  if [[ "$action" = abort ]]; then
    output="$(cl merge-finish abort codex/other 2>&1)" || code=$?
  else
    output="$(cl merge-verify --resume codex/other 2>&1)" || code=$?
  fi
  [[ "$code" != 0 ]]
  assert_contains "$output" 'codex/owner（阶段 owner）持有'
  [[ -f "$lock/owner.json" && ! -f "$journal" ]]
done
cl merge-finish abort codex/owner
[[ ! -d "$lock" ]]

mkdir -p "$lock"
cp -- "$saved" "$lock/owner.json"
output="$(cl merge-verify --resume codex/owner)"
assert_contains "$output" 'blocked=0 rerun_approval=none txn=1'
[[ -f "$journal" ]]

# Git 已撤销，阶段还没复位时中断。
rm -- "$journal"
git merge --abort
assert_eq '"merging"' "$(cl state get owner phase)"
[[ -f "$lock/owner.json" ]]
cl merge-finish abort codex/owner
assert_eq '"review"' "$(cl state get owner phase)"
[[ ! -d "$lock" ]]
printf '# 继续实现\n' >"$TEST_TMP/brief.md"
cl brief owner "$TEST_TMP/brief.md"
export TEST_FAKE_CODEX_BODY='printf "continued\n" >>base.txt'
assert_contains "$(cl run-codex owner owner)" 'exit=0'
