#!/usr/bin/env bash
printf 'CL-T20 命令已启动后包装器异常退出，活跃命令仍持有锁\n'
. "$(dirname "$0")/lib.sh"
test_repo

fixture="$TEST_TMP/injected/scripts"
mkdir -p "$fixture"
cp -- "$TEST_SCRIPTS/env.sh" "$TEST_SCRIPTS/lib.sh" "$TEST_SCRIPTS/lock.sh" "$fixture"
cl_py - "$(cl_native_path "$TEST_SCRIPTS/lock.py")" "$(cl_native_path "$fixture/lock.py")" <<'PY'
from pathlib import Path
import sys

original, injected = map(Path, sys.argv[1:])
code = original.read_text(encoding="utf-8")
needle = "                code = child.wait(timeout=timeout or None)\n"
assert code.count(needle) == 1
injection = """                deadline = time.monotonic() + 20
                started = Path(os.environ["TEST_EXCEPTION_STARTED"])
                while not started.exists() and time.monotonic() < deadline:
                    time.sleep(0.05)
                if not started.exists():
                    raise OSError("fixture: command did not start")
                raise OSError("fixture: supervisor failed after launch")
"""
injected.write_bytes(code.replace(needle, injection).encode("utf-8"))
PY

export TEST_EXCEPTION_STARTED="$TEST_TMP/started"
export TEST_EXCEPTION_RELEASE="$TEST_TMP/release"
export TEST_EXCEPTION_FINISHED="$TEST_TMP/finished"
cleanup_exception_test() {
  touch "$TEST_EXCEPTION_RELEASE"
  local limit=$((SECONDS + 5))
  while [[ -e "$TEST_EXCEPTION_STARTED" && ! -e "$TEST_EXCEPTION_FINISHED" && "$SECONDS" -lt "$limit" ]]; do
    sleep 0.05
  done
  test_cleanup
}
trap cleanup_exception_test EXIT

# Keep the command's I/O out of a capture pipe so a surviving child cannot
# delay the test's observation of the failed supervisor.
code=0
bash "$fixture/lock.sh" run full-suite -- bash -c '
  touch "$TEST_EXCEPTION_STARTED"
  limit=$((SECONDS + 35))
  while [[ ! -e "$TEST_EXCEPTION_RELEASE" && "$SECONDS" -lt "$limit" ]]; do sleep 0.05; done
  touch "$TEST_EXCEPTION_FINISHED"
' >"$TEST_TMP/first.log" 2>&1 || code=$?
assert_eq 1 "$code"
assert_contains "$(cat "$TEST_TMP/first.log")" 'fixture: supervisor failed after launch'
[[ -f "$TEST_EXCEPTION_STARTED" && ! -e "$TEST_EXCEPTION_FINISHED" ]]
[[ -f "$CODEX_LEAD_HOME/locks/full-suite/owner.json" ]]
assert_contains "$(cl lock status full-suite)" 'alive=true'
code=0
output="$(cl lock run full-suite -- false 2>&1)" || code=$?
assert_eq 75 "$code"
assert_contains "$output" 'acquired=0'
touch "$TEST_EXCEPTION_RELEASE"
assert_contains "$(cl lock run full-suite --wait 15 -- bash -c 'test -f "$TEST_EXCEPTION_FINISHED"')" 'acquired=1 exit=0'
