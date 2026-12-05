#!/usr/bin/env bash
printf 'CL-T10 机器锁回收、等待超时和跨主机保留\n'
. "$(dirname "$0")/lib.sh"
test_repo

export TEST_LOCK_READY="$TEST_TMP/ready"
export TEST_LOCK_RELEASE="$TEST_TMP/release"
cl lock run full-suite -- bash -c '
  touch "$TEST_LOCK_READY"
  limit=$((SECONDS + 40))
  while [ ! -f "$TEST_LOCK_RELEASE" ] && [ "$SECONDS" -lt "$limit" ]; do sleep 0.1; done
' >"$TEST_TMP/holder.log" 2>&1 &
holder=$!
limit=$((SECONDS + 20))
while [ ! -f "$TEST_LOCK_READY" ] && [ "$SECONDS" -lt "$limit" ]; do sleep 0.1; done
test -f "$TEST_LOCK_READY" || { cat "$TEST_TMP/holder.log"; exit 1; }
assert_contains "$(cl lock status full-suite)" 'alive=true'
clear_code=0
clear_output="$(cl lock clear full-suite --force 2>&1)" || clear_code=$?
assert_eq 1 "$clear_code"
assert_contains "$clear_output" '仍有活跃进程'
timed_out=0
output="$(cl lock run full-suite --wait 0.3 -- false 2>&1)" || timed_out=$?
touch "$TEST_LOCK_RELEASE"
wait "$holder"
assert_eq 75 "$timed_out"
assert_contains "$output" '等待锁超时'
assert_contains "$output" 'command'
assert_contains "$(cl lock status full-suite)" 'locks=0'

locks="$CODEX_LEAD_HOME/locks"
seed_holder() {
  local name="$1" host="$2"
  mkdir -p "$locks/$name"
  cl_py - "$(cl_native_path "$locks/$name/owner.json")" "$host" <<'PY'
import json, os, pathlib, socket, sys
path, host = sys.argv[1:]
pathlib.Path(path).write_text(json.dumps(dict(pid=os.getpid(), host=host or socket.gethostname(),
                                             started="2001-01-01T00:00:00Z", command=["finished"])),
                              encoding="utf-8")
PY
}

seed_holder dead ''
assert_contains "$(cl lock status dead)" 'alive=false'
assert_contains "$(cl lock run dead -- printf '回收成功\n')" '回收成功'
test ! -d "$locks/dead"

seed_holder foreign definitely-a-different-host
assert_contains "$(cl lock status foreign)" 'alive=unknown'
timed_out=0
output="$(cl lock run foreign --wait 0.2 -- true 2>&1)" || timed_out=$?
assert_eq 75 "$timed_out"
assert_contains "$output" 'definitely-a-different-host'
test -f "$locks/foreign/owner.json"
