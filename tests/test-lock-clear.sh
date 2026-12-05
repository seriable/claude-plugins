#!/usr/bin/env bash
printf 'CL-T28 前次开机与未知进程的锁清理\n'
. "$(dirname "$0")/lib.sh"
test_repo
export TEST_BOOT_RECORD="$TEST_TMP/boot.json"
cl lock run boot-probe -- bash -c 'cp -- "$CODEX_LEAD_HOME/locks/boot-probe/owner.json" "$TEST_BOOT_RECORD"'

live_pid="$$"
if [[ -r "/proc/$$/winpid" ]]; then live_pid="$(cat "/proc/$$/winpid")"; fi
cl lock _alive "$live_pid"
boot_available="$(cl_py - "$(cl_native_path "$TEST_BOOT_RECORD")" "$(cl_native_path "$CODEX_LEAD_HOME/locks")" "$live_pid" <<'PY'
import json
from datetime import datetime, timezone
import os
from pathlib import Path
import sys
import time
from uuid import uuid4

source, root = map(Path, sys.argv[1:3])
record = json.loads(source.read_text(encoding="utf-8"))
if sys.platform in ("linux", "darwin", "win32"):
    assert type(record["boot_time"]) is int, record
    assert 0 < record["boot_time"] <= time.time() + 60, record
record.update(pid=os.getpid(), command=["ended"])
record.pop("child_pid", None)
record.pop("child_created", None)
if os.name == "nt":
    # Simulate a Job whose keeper disappeared without leaving completion evidence.
    identity = uuid4().hex
    record.update(job=f"Global\\codex-lead-{identity}", job_ended=f".job-ended.{identity}",
                  boot_id="windows:12345678-1234-1234-1234-123456789abc")
else:
    record["process_group"] = 0  # unavailable process-group evidence

names = ["unknown", "old-boot"]
if os.name == "nt":
    names += ["clock-shift", "large-clock-shift"]
for name in names:
    target = root / name
    target.mkdir()
    value = record.copy()
    if name == "old-boot":
        value["pid"] = int(sys.argv[3])  # A live PID reused after a reboot.
        if os.name == "nt":
            value["boot_time"] -= 1200
            value["started"] = datetime.fromtimestamp(value["boot_time"], timezone.utc).isoformat()
        elif record["boot_id"]:
            value["boot_id"] = f"{record['boot_id'].split(':', 1)[0]}:{uuid4()}"
    elif name in ("clock-shift", "large-clock-shift"):
        value["pid"] = int(sys.argv[3])
        value["boot_time"] -= 120 if name == "clock-shift" else 1200
    (target / "owner.json").write_text(json.dumps(value), encoding="utf-8")
    if os.name == "nt" and name != "unknown":
        (target / value["job_ended"]).touch()
print(int(bool(record["boot_time"] if os.name == "nt" else record["boot_id"])))
PY
)"

status="$(cl lock status unknown)"
assert_contains "$status" 'alive=unknown'
[[ "$status" != *'windows:12345678-1234-1234-1234-123456789abc'* ]]
code=0
output="$(cl lock clear unknown 2>&1)" || code=$?
assert_eq 1 "$code"
assert_contains "$output" '--force'
assert_contains "$output" '核对依据：'
[[ -f "$CODEX_LEAD_HOME/locks/unknown/owner.json" ]]
assert_contains "$(cl lock clear unknown --force)" 'cleared=1'
[[ ! -e "$CODEX_LEAD_HOME/locks/unknown" ]]
if [[ -d "$CODEX_LEAD_HOME/locks/clock-shift" ]]; then
  for name in clock-shift large-clock-shift; do
    assert_contains "$(cl lock status "$name")" 'alive=true'
    if cl lock clear "$name" --force; then exit 1; fi
    [[ -f "$CODEX_LEAD_HOME/locks/$name/owner.json" ]]
  done
fi
if [[ "$boot_available" = 1 ]]; then
  assert_contains "$(cl lock status old-boot)" 'alive=false'
  assert_contains "$(cl lock clear old-boot)" 'cleared=1'
  [[ ! -e "$CODEX_LEAD_HOME/locks/old-boot" ]]
else
  printf '当前系统无启动标识，跳过前次开机回收断言\n'
fi
