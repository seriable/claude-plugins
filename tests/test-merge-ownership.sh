#!/usr/bin/env bash
printf 'CL-T12 跨阶段合入拒绝误操作并等待事务释放\n'
. "$(dirname "$0")/lib.sh"
test_repo
test_stage alpha
test_stage beta
for stage in alpha beta; do
  printf '%s\n' "$stage" >"$CODEX_LEAD_WT_ROOT/$stage/$stage.txt"
  cl state set "$stage" reviewed_commit "\"$(cl snapshot "$stage")\""
done
cl merge-verify codex/alpha

for action in verify resume abort commit; do
  code=0
  case "$action" in
    verify) output="$(cl merge-verify codex/beta 2>&1)" || code=$? ;;
    resume) output="$(cl merge-verify --resume codex/beta 2>&1)" || code=$? ;;
    abort) output="$(cl merge-finish abort codex/beta 2>&1)" || code=$? ;;
    commit) output="$(cl merge-finish commit '不应提交' --branch codex/beta 2>&1)" || code=$? ;;
  esac
  [[ "$code" != 0 ]]
  assert_contains "$output" 'codex/alpha'
  assert_contains "$output" '阶段 alpha'
  assert_contains "$output" '这是另一阶段的事务，请等待'
  if [[ "$action" = verify || "$action" = resume ]]; then
    assert_contains "$output" 'txn=0'
  fi
  git rev-parse --verify MERGE_HEAD >/dev/null
done

log="$TEST_TMP/waiting.log"
cl merge-verify --wait 35 codex/beta >"$log" 2>&1 &
waiter=$!
limit=$((SECONDS + 15))
while ! grep -q '这是另一阶段的事务，请等待' "$log" && [[ "$SECONDS" -lt "$limit" ]]; do sleep 0.1; done
grep -q '阶段 alpha' "$log"
cl merge-finish abort codex/alpha
wait "$waiter" || { cat "$log"; exit 1; }
assert_eq "$(git rev-parse codex/beta)" "$(git rev-parse MERGE_HEAD)"
cl merge-finish abort --branch codex/beta
