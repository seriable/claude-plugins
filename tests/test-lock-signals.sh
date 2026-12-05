#!/usr/bin/env bash
printf 'CL-T27 Unix 中断信号转发并释放锁\n'
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) printf '跳过 Unix 进程组测试（Windows）\n'; exit 0 ;;
esac
. "$(dirname "$0")/lib.sh"
test_repo

cl_py - "$TEST_SCRIPTS/lock.sh" "$CODEX_LEAD_HOME/locks" "$TEST_TMP" <<'PY'
from pathlib import Path
import os
import signal
import subprocess
import sys
import time

script, root, temp = sys.argv[1:]
child_script = """
from pathlib import Path
import signal
import sys
import time

ready, received, stop = map(Path, sys.argv[1:])
def interrupted(number, frame):
    received.write_text(str(number), encoding="ascii")
    sys.exit(0)
for number in (signal.SIGINT, signal.SIGTERM):
    signal.signal(number, interrupted)
ready.touch()
deadline = time.monotonic() + 45
while time.monotonic() < deadline and not stop.exists():
    time.sleep(0.05)
"""

for signum, expected in ((signal.SIGINT, 130), (signal.SIGTERM, 143)):
    name = f"signal-{signum.value}"
    ready, received, stop = (Path(temp, f"{name}-{suffix}")
                             for suffix in ("ready", "received", "stop"))
    wrapper = subprocess.Popen(["bash", script, "run", name, "--", sys.executable, "-c", child_script,
                                str(ready), str(received), str(stop)], stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, text=True, start_new_session=True)
    try:
        deadline = time.monotonic() + 20
        while not ready.exists() and wrapper.poll() is None and time.monotonic() < deadline:
            time.sleep(0.05)
        assert ready.exists(), "protected command did not start"
        # Popen created this isolated, test-owned foreground process group.
        os.killpg(wrapper.pid, signum)
        output, _ = wrapper.communicate(timeout=10)
        assert received.read_text(encoding="ascii") == str(signum.value)
        assert wrapper.returncode == expected, (wrapper.returncode, output)
        assert f"acquired=1 exit={expected}" in output, output
        assert not Path(root, name).exists(), output
    finally:
        if wrapper.poll() is None:
            stop.touch()
            wrapper.communicate(timeout=10)
PY
