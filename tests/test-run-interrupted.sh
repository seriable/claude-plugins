#!/usr/bin/env bash
printf 'CL-T13 Codex 包装中断后等待子进程并重送补充说明\n'
. "$(dirname "$0")/lib.sh"
test_repo
test_stage stage
source_file="$TEST_TMP/说明.md"
printf '# 阶段说明\n' >"$source_file"
cl brief stage "$source_file"
printf '中断后仍需送达\n' >"$source_file"
cl addenda add stage "$source_file"

mv -- "$TEST_TMP/bin/codex" "$TEST_TMP/bin/real-fake"
export TEST_CHILD_READY="$TEST_TMP/ready" TEST_CHILD_RELEASE="$TEST_TMP/release"
export TEST_NEXT_CODEX="$TEST_TMP/bin/real-fake"
cat >"$TEST_TMP/bin/codex" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
if [[ -e "$TEST_CHILD_RELEASE" ]]; then exec "$TEST_NEXT_CODEX" "$@"; fi
printf 'session id: 87654321-4321-4321-4321-cba987654321\n'
touch "$TEST_CHILD_READY"
limit=$((SECONDS + 45))
while [[ ! -e "$TEST_CHILD_RELEASE" && "$SECONDS" -lt "$limit" ]]; do sleep 0.05; done
exit 42
FAKE
chmod +x "$TEST_TMP/bin/codex"
cl run-codex stage stage >"$TEST_TMP/first.log" 2>&1 &
launcher=$!
trap 'touch "$TEST_CHILD_RELEASE"; wait "$launcher" 2>/dev/null || true; test_cleanup' EXIT
limit=$((SECONDS + 35))
while [[ ! -e "$TEST_CHILD_READY" && "$SECONDS" -lt "$limit" ]]; do sleep 0.1; done
if [[ ! -e "$TEST_CHILD_READY" ]]; then cat "$TEST_TMP/first.log"; exit 1; fi

current="$TEST_RUNS/stage/state.json"
cl_py - "$(cl_native_path "$current")" <<'PY'
import json
import os
from pathlib import Path
import signal
import socket
import sys

data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
run = data["runs"][-1]
assert data["phase"] == "running" and data["addenda"] == {"01": "included"}
assert run["host"] == socket.gethostname() and run["id"] == "stage-r1"
pid = run["pid"]
assert type(pid) is int and pid > 1 and pid not in (os.getpid(), os.getppid())
os.kill(pid, signal.SIGTERM if os.name == "nt" else signal.SIGKILL)
PY
code=0
output="$(cl run-codex stage stage 2>&1)" || code=$?
assert_eq 75 "$code"
assert_contains "$output" '阶段 stage 的 Codex 仍在运行（pid '
assert_eq 'exit=75 reason=running' "${output##*$'\n'}"
touch "$TEST_CHILD_RELEASE"
wait "$launcher" || true

first_session="$TEST_RUNS/stage/logs/stage-r1.session"
[[ ! -s "$first_session" ]]
session=87654321-4321-4321-4321-cba987654321
assert_contains "$(cl state get stage runs)" "\"session\": \"$session\""
assert_eq "$session" "$(cat "$first_session")"
assert_contains "$(cat "$current")" "\"session\": \"$session\""

export TEST_FAKE_CODEX_BODY='printf "changed\n" >base.txt'
output="$(cl run-codex stage stage)"
assert_contains "$output" 'changed=1 addenda_included=1'
assert_contains "$(cat "$TEST_FAKE_CODEX_CAPTURE")" $'## Addendum 01\n\n中断后仍需送达'
assert_contains "$(cl state get stage runs)" '"reason": "interrupted"'
cl addenda confirm stage 01
assert_eq '{"01": "confirmed"}' "$(cl state get stage addenda)"
