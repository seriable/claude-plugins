#!/usr/bin/env bash
printf 'CL-T14 全量测试包装进程退出后，存活后代仍持有锁\n'
. "$(dirname "$0")/lib.sh"
test_repo
cl_python

first="$TEST_TMP/first.py"
ready="$TEST_TMP/ready"
release="$TEST_TMP/release"
finished="$TEST_TMP/finished"
cat >"$first" <<'PY'
import os
from pathlib import Path
import sys
import time

ready, release, finished = map(Path, sys.argv[1:])
ready.write_text(str(os.getpid()), encoding="utf-8")
deadline = time.monotonic() + 45
while not release.exists() and time.monotonic() < deadline:
    time.sleep(0.05)
finished.touch()
PY
cl lock run full-suite -- "$CL_PYTHON" "$(cl_native_path "$first")" \
  "$(cl_native_path "$ready")" "$(cl_native_path "$release")" "$(cl_native_path "$finished")" >"$TEST_TMP/first.log" 2>&1 &
launcher=$!
cleanup_orphan_test() {
  touch "$release"
  wait "$launcher" 2>/dev/null || true
  local limit=$((SECONDS + 3))
  while [[ -e "$ready" && ! -e "$finished" && "$SECONDS" -lt "$limit" ]]; do sleep 0.05; done
  test_cleanup
}
trap cleanup_orphan_test EXIT
limit=$((SECONDS + 25))
while [[ ! -s "$ready" && "$SECONDS" -lt "$limit" ]]; do sleep 0.1; done
if [[ ! -s "$ready" ]]; then cat "$TEST_TMP/first.log"; exit 1; fi

owner="$CODEX_LEAD_HOME/locks/full-suite/owner.json"
cl_py - "$(cl_native_path "$owner")" "$(cl_native_path "$first")" "$(cat "$ready")" <<'PY'
import json
import os
from pathlib import Path
import signal
import socket
import sys

owner, script, leaf = sys.argv[1:]
record = json.loads(Path(owner).read_text(encoding="utf-8"))
assert record["host"] == socket.gethostname()
assert record["command"][1] == script
pids = [record["pid"], record["child_pid"]]
assert len(set(pids + [int(leaf), os.getpid(), os.getppid()])) == 5
assert all(isinstance(pid, int) and pid > 1 for pid in pids)
for pid in pids:
    os.kill(pid, signal.SIGTERM if os.name == "nt" else signal.SIGKILL)
PY

code=0
attempt="$(cl lock run full-suite --wait 0.2 -- false 2>&1)" || code=$?
assert_eq 75 "$code" || { printf '%s\n' "$attempt"; exit 1; }
assert_contains "$attempt" 'acquired=0'
[[ ! -e "$finished" ]]
status="$(cl lock status full-suite)"
assert_contains "$status" 'alive=true'
cl_py -c 'import json, sys
line = sys.stdin.readline()
assert int(sys.argv[1]) in json.loads(line[line.index("{"):])["protected_pids"]
' "$(cat "$ready")" <<<"$status"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    fixture="$TEST_TMP/denied/scripts"
    mkdir -p "$fixture"
    cp -- "$TEST_SCRIPTS/env.sh" "$TEST_SCRIPTS/lib.sh" "$TEST_SCRIPTS/lock.sh" "$fixture"
    cl_py - "$(cl_native_path "$TEST_SCRIPTS/lock.py")" "$(cl_native_path "$fixture/lock.py")" "$(cl_native_path "$owner")" <<'PY'
import json
from pathlib import Path
import sys

original, injected, owner = map(Path, sys.argv[1:])
code = original.read_text(encoding="utf-8")
needle = '        job = kernel.OpenJobObjectW(0x0004, False, record["job"])  # JOB_OBJECT_QUERY'
assert code.count(needle) == 1
injected.write_bytes(code.replace(needle, "        job = None\n        ctypes.set_last_error(5)").encode("utf-8"))
record = json.loads(owner.read_text(encoding="utf-8"))
record["boot_time"] -= 1200
owner.write_text(json.dumps(record), encoding="utf-8")
PY
    cp -- "$owner" "$TEST_TMP/denied-owner.json"
    assert_contains "$(bash "$fixture/lock.sh" status full-suite)" 'alive=unknown'
    code=0
    attempt="$(bash "$fixture/lock.sh" run full-suite -- false 2>&1)" || code=$?
    assert_eq 75 "$code"
    assert_contains "$attempt" 'acquired=0'
    code=0
    attempt="$(bash "$fixture/lock.sh" clear full-suite 2>&1)" || code=$?
    assert_eq 1 "$code"
    assert_contains "$attempt" 'cleared=0'
    cmp "$TEST_TMP/denied-owner.json" "$owner"
    [[ ! -e "$finished" ]]
    ;;
esac

touch "$release"
limit=$((SECONDS + 15))
while [[ "$SECONDS" -lt "$limit" ]]; do
  status="$(cl lock status full-suite)"
  if [[ "$status" = *alive=false* ]]; then break; fi
  sleep 0.1
done
assert_contains "$status" 'alive=false'
export TEST_LOCK_FINISHED="$finished"
cl lock run full-suite --wait 20 -- bash -c 'test -f "$TEST_LOCK_FINISHED"' >"$TEST_TMP/second.log" 2>&1 ||
  { cat "$TEST_TMP/second.log"; exit 1; }
assert_contains "$(cat "$TEST_TMP/second.log")" 'acquired=1'
