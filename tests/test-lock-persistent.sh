#!/usr/bin/env bash
printf 'CL-T29 持久锁报告事务身份并由合入流程释放\n'
. "$(dirname "$0")/lib.sh"
test_repo

export TEST_PERSISTENT_LOCK="$TEST_SCRIPTS/lock.sh"
export TEST_PERSISTENT_TXN='{"branch":"codex/fixture","stage":"fixture"}'
cl lock _run verify-operation -- bash -c '
  bash "$TEST_PERSISTENT_LOCK" _reserve merge-test "$TEST_PERSISTENT_TXN" merge-verify.sh codex/fixture
'
output="$(cl lock status merge-test)"
assert_contains "$output" 'alive=n/a persistent=1'
assert_contains "$output" '"branch": "codex/fixture"'
assert_contains "$output" '"stage": "fixture"'
code=0
output="$(cl lock clear merge-test --force 2>&1)" || code=$?
assert_eq 1 "$code"
assert_contains "$output" 'merge-finish.sh'
[[ -f "$CODEX_LEAD_HOME/locks/merge-test/transaction.json" ]]
cl lock _release merge-test
assert_contains "$(cl lock status merge-test)" 'locks=0'
