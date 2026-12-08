"""codex-lead 的本机锁：由 lock.sh 调用，参数为 <锁目录> <bash 路径> <动作> ..."""
from contextlib import contextmanager
from datetime import datetime, timezone
import errno
from functools import lru_cache
import json
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import sys
import time
from uuid import UUID, uuid4

root, bash, *args = sys.argv[1:]
root = Path(root)
host = socket.gethostname()
usage = "用法：lock.sh run <name> [--wait <秒>] [--timeout <秒>] -- <命令> | status [<name>] | clear <name> [--force]"
unqueried = object()


def query_windows(info_class, result):
    import ctypes
    from ctypes import wintypes

    query = ctypes.WinDLL("ntdll").NtQuerySystemInformation
    query.argtypes = (wintypes.ULONG, ctypes.c_void_p, wintypes.ULONG, ctypes.c_void_p)
    query.restype = wintypes.LONG
    return query(info_class, ctypes.byref(result), ctypes.sizeof(result), None) == 0


@lru_cache(maxsize=1)
def boot_id():
    try:
        if sys.platform.startswith("linux"):
            token = Path("/proc/sys/kernel/random/boot_id").read_text(encoding="ascii").strip()
            return f"linux:{UUID(token)}"
        if sys.platform == "darwin":
            token = subprocess.check_output(["sysctl", "-n", "kern.bootsessionuuid"],
                                            text=True, stderr=subprocess.DEVNULL).strip()
            return f"darwin:{UUID(token)}"
    except (AttributeError, OSError, ValueError, subprocess.SubprocessError):
        pass
    return None


@lru_cache(maxsize=1)
def boot_time():
    # Windows 的 BCD 标识跨开机不变，因此用开机时间判断。
    try:
        if sys.platform.startswith("linux"):
            stat = Path("/proc/stat").read_text(encoding="ascii")
            match = re.search(r"(?m)^btime\s+(\d+)$", stat)
            if match:
                return int(match[1])
        if sys.platform == "darwin":
            output = subprocess.check_output(["sysctl", "-n", "kern.boottime"],
                                             text=True, stderr=subprocess.DEVNULL)
            match = re.search(r"\bsec\s*=\s*(\d+)", output)
            if match:
                return int(match[1])
        if os.name == "nt":
            import ctypes

            class TimeOfDay(ctypes.Structure):
                _fields_ = [("boot", ctypes.c_int64), ("current", ctypes.c_int64),
                            ("zone_bias", ctypes.c_int64), ("zone", ctypes.c_uint32),
                            ("reserved", ctypes.c_uint32), ("boot_bias", ctypes.c_uint64),
                            ("sleep_bias", ctypes.c_uint64)]

            result = TimeOfDay()
            if query_windows(3, result) and result.boot:
                return result.boot // 10_000_000 - 11_644_473_600
    except (AttributeError, OSError, ValueError, subprocess.SubprocessError):
        pass
    return None


def windows_creation_time(pid):
    import ctypes
    from ctypes import wintypes

    kernel = ctypes.WinDLL("kernel32")
    kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.GetProcessTimes.argtypes = (wintypes.HANDLE,) + (ctypes.POINTER(wintypes.FILETIME),) * 4
    kernel.GetProcessTimes.restype = wintypes.BOOL
    kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
    process = kernel.OpenProcess(0x1000, False, pid)  # QUERY_LIMITED_INFORMATION
    if not process:
        return None
    try:
        times = [wintypes.FILETIME() for _ in range(4)]
        if kernel.GetProcessTimes(process, *(ctypes.byref(value) for value in times)):
            created = times[0]
            return (created.dwHighDateTime << 32) | created.dwLowDateTime
    finally:
        kernel.CloseHandle(process)
    return None


def windows_prior_boot(record):
    stored, current = record.get("boot_time"), boot_time()
    if type(stored) is not int or stored <= 0 or current is None or abs(stored - current) <= 600:
        return False
    # The caller has already ruled out an active or unqueryable recorded Job.
    child = record.get("child_pid")
    if child is not None and alive(child) is not False:
        original = record.get("child_created")
        if type(original) is not int or alive(child) is not True:
            return False
        creation = windows_creation_time(child)
        if creation is None or creation <= original:
            return False
    owner = record.get("pid")
    status = alive(owner)
    if status is not True:
        return status is False
    try:
        started = datetime.fromisoformat(record["started"])
        if started.utcoffset() is None:
            return False
        # Older journals recorded whole seconds. Require a later second.
        cutoff = (int(started.timestamp()) + 11_644_473_601) * 10_000_000
    except (KeyError, TypeError, ValueError, OverflowError):
        return False
    creation = windows_creation_time(owner)
    return creation is not None and creation >= cutoff


def prior_boot(record):
    if record.get("host") != host:
        return False
    if os.name == "nt":
        return windows_prior_boot(record)
    stored = record.get("boot_id")
    if not isinstance(stored, str):
        return False
    current = boot_id()
    pattern = r"(?:linux|darwin):[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}"
    return (current is not None and re.fullmatch(pattern, stored) is not None
            and stored.split(":", 1)[0] == current.split(":", 1)[0] and stored != current)


def alive(pid):
    if type(pid) is not int or not 0 < pid < 2**31:
        return None
    if os.name == "nt":
        import ctypes
        from ctypes import wintypes
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
        kernel.OpenProcess.restype = wintypes.HANDLE
        kernel.WaitForSingleObject.argtypes = (wintypes.HANDLE, wintypes.DWORD)
        kernel.WaitForSingleObject.restype = wintypes.DWORD
        kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
        handle = kernel.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
        if not handle:
            return False if ctypes.get_last_error() == 87 else None
        try:
            result = kernel.WaitForSingleObject(handle, 0)
            return {0: False, 258: True}.get(result)
        finally:
            kernel.CloseHandle(handle)
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except OSError:
        return None
    try:
        status = subprocess.check_output(["ps", "-p", str(pid), "-o", "stat="], text=True)
        if status.strip().startswith("Z"):
            return False
    except (OSError, subprocess.SubprocessError):
        pass
    return True


def windows_job():
    import ctypes
    from ctypes import wintypes

    class Accounting(ctypes.Structure):
        _fields_ = [(field, ctypes.c_int64) for field in ("user", "kernel", "period_user", "period_kernel")]
        _fields_ += [(field, wintypes.DWORD) for field in ("faults", "total", "active", "terminated")]

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.argtypes = (ctypes.c_void_p, wintypes.LPCWSTR)
    kernel.CreateJobObjectW.restype = wintypes.HANDLE
    kernel.OpenJobObjectW.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.LPCWSTR)
    kernel.OpenJobObjectW.restype = wintypes.HANDLE
    kernel.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel.OpenProcess.restype = wintypes.HANDLE
    kernel.AssignProcessToJobObject.argtypes = (wintypes.HANDLE, wintypes.HANDLE)
    kernel.AssignProcessToJobObject.restype = wintypes.BOOL
    kernel.QueryInformationJobObject.argtypes = (wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p,
                                                  wintypes.DWORD, ctypes.c_void_p)
    kernel.QueryInformationJobObject.restype = wintypes.BOOL
    kernel.CloseHandle.argtypes = (wintypes.HANDLE,)
    return ctypes, kernel, Accounting


def retain_job(job, ended):
    # 名称只有在存在打开句柄时才可查询。独立进程保留句柄，
    # 即使持锁进程和命令包装进程一起被强制结束。
    watcher = """
import ctypes
from ctypes import wintypes
from pathlib import Path
import sys
import time
job = int(sys.argv[1])
kernel = ctypes.WinDLL('kernel32')
query = kernel.QueryInformationJobObject
query.argtypes = (wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD, ctypes.c_void_p)
query.restype = wintypes.BOOL
buffer = (ctypes.c_uint64 * 6)()
fields = ctypes.cast(buffer, ctypes.POINTER(ctypes.c_uint32))
while not query(job, 1, ctypes.byref(buffer), ctypes.sizeof(buffer), None) or fields[10]:
    time.sleep(0.1)
Path(sys.argv[2]).touch()
"""
    startup = subprocess.STARTUPINFO(lpAttributeList={"handle_list": [job]})
    os.set_handle_inheritable(job, True)
    try:
        return subprocess.Popen([sys.executable, "-c", watcher, str(job), str(ended)], startupinfo=startup,
                                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW,
                                cwd=os.path.dirname(sys.executable))
    finally:
        os.set_handle_inheritable(job, False)


@contextmanager
def protect(child, record, path):
    if os.name != "nt":
        record["process_group"] = child.pid

        def stop_group():
            # 先请求退出，十秒后仍有成员就强制结束。
            for signum, grace in ((signal.SIGTERM, 10), (signal.SIGKILL, 5)):
                try:
                    os.killpg(child.pid, signum)
                except ProcessLookupError:
                    return
                deadline = time.monotonic() + grace
                while time.monotonic() < deadline and protected_alive(record, path) is not False:
                    time.sleep(0.1)

        yield None, stop_group
        return
    ctypes, kernel, _ = windows_job()
    kernel.TerminateJobObject.argtypes = (ctypes.c_void_p, ctypes.c_uint)
    kernel.TerminateJobObject.restype = ctypes.c_int
    identity = uuid4().hex
    name = f"Global\\codex-lead-{identity}"
    job = kernel.CreateJobObjectW(None, name)
    if not job:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        process = kernel.OpenProcess(0x0101, False, child.pid)  # SET_QUOTA | TERMINATE
        if not process:
            raise ctypes.WinError(ctypes.get_last_error())
        try:
            if not kernel.AssignProcessToJobObject(job, process):
                raise ctypes.WinError(ctypes.get_last_error())
        finally:
            kernel.CloseHandle(process)
        ended = f".job-ended.{identity}"
        keeper = retain_job(job, path / ended)
        record["job"] = name
        record["job_ended"] = ended
        yield keeper, lambda: kernel.TerminateJobObject(job, 1)
    finally:
        kernel.CloseHandle(job)


def protected_alive(record, path):
    if os.name == "nt" and isinstance(record.get("job"), str):
        ctypes, kernel, Accounting = windows_job()
        job = kernel.OpenJobObjectW(0x0004, False, record["job"])  # JOB_OBJECT_QUERY
        if not job:
            ended = record.get("job_ended", "")
            if (ctypes.get_last_error() == 2 and isinstance(ended, str)
                    and re.fullmatch(r"\.job-ended\.[0-9a-f]{32}", ended) and (path / ended).is_file()):
                return False
            return None
        try:
            result = Accounting()
            if kernel.QueryInformationJobObject(job, 1, ctypes.byref(result), ctypes.sizeof(result), None):
                return result.active > 0
            return None
        finally:
            kernel.CloseHandle(job)
    if os.name != "nt" and type(record.get("process_group")) is int:
        group = record["process_group"]
        if group <= 1:
            return None
        try:
            os.killpg(group, 0)
        except ProcessLookupError:
            return False
        except OSError:
            return None
        # 容器的 PID 1 未必回收孤儿进程。僵尸不能再运行命令。
        members = group_members(group)
        if members and all(status.startswith("Z") for _, status in members):
            return False
        return True
    return alive(record["child_pid"]) if "child_pid" in record else False


def group_members(group):
    try:
        table = subprocess.check_output(["ps", "-A", "-o", "pid=,pgid=,stat="], text=True)
        return [(int(pid), status) for pid, pgid, status in map(str.split, table.splitlines())
                if int(pgid) == group]
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


def protected_pids(record):
    if os.name == "nt" and isinstance(record.get("job"), str):
        ctypes, kernel, _ = windows_job()
        job = kernel.OpenJobObjectW(0x0004, False, record["job"])
        if not job:
            return None
        try:
            # JOBOBJECT_BASIC_PROCESS_ID_LIST starts with two DWORDs, followed by native IDs.
            for capacity in (16, 64, 256, 1024, 4096):
                class Ids(ctypes.Structure):
                    _fields_ = [("assigned", ctypes.c_uint32), ("count", ctypes.c_uint32),
                                ("pids", ctypes.c_size_t * capacity)]
                result = Ids()
                if kernel.QueryInformationJobObject(job, 3, ctypes.byref(result), ctypes.sizeof(result), None):
                    return list(result.pids[:result.count])
                if ctypes.get_last_error() != 234:  # ERROR_MORE_DATA
                    break
            return None
        finally:
            kernel.CloseHandle(job)
    if os.name != "nt" and type(record.get("process_group")) is int:
        members = group_members(record["process_group"])
        return None if members is None else [pid for pid, status in members if not status.startswith("Z")]
    return None


def lock_path(name):
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]*", name) or name.endswith("."):
        raise ValueError(f"无效的锁名称：{name}")
    return root / name


def owner(path):
    try:
        value = json.loads((path / "owner.json").read_text(encoding="utf-8"))
        return value if isinstance(value, dict) else {}
    except (OSError, ValueError):
        return {}


@contextmanager
def guard(path):
    # 串行修改锁目录，防止两个等待者同时回收已死持有者的锁。
    with (root / f".{path.name}.guard").open("a+b") as handle:
        if os.name == "nt":
            import msvcrt
            while True:
                try:
                    handle.seek(0)
                    msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except OSError as error:
                    if error.errno not in (errno.EACCES, errno.EAGAIN, errno.EDEADLK):
                        raise
                    time.sleep(0.05)
        else:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def save(path, record):
    temporary = path / ".owner.tmp"
    temporary.write_text(json.dumps(record, ensure_ascii=False) + "\n", encoding="utf-8")
    temporary.replace(path / "owner.json")


def remove(path):
    # 仅清理锁预期的文件。未知内容保留供人工调查。
    if path.is_symlink():
        raise ValueError(f"拒绝清理非真实锁目录：{path}")
    allowed = {"owner.json", ".owner.tmp", "transaction.json", ".transaction.tmp"}
    entries = list(path.iterdir())
    if any((entry.name not in allowed
            and not re.fullmatch(r"\.ready\.[0-9]+|\.job-ended\.[0-9a-f]{32}", entry.name))
           or not entry.is_file() for entry in entries):
        raise ValueError(f"锁目录中有未知文件：{path}")
    for entry in entries:
        entry.unlink()
    path.rmdir()


def holder(pid, command, persistent=False):
    return dict(pid=pid, host=host,
                started=datetime.now(timezone.utc).isoformat(timespec="seconds"),
                command=command, persistent=persistent, boot_id=boot_id(), boot_time=boot_time())


def holder_alive(path, record):
    if record.get("host") != host:
        return None
    try:
        has_windows_job = os.name == "nt" and isinstance(record.get("job"), str)
        if has_windows_job:
            command_state = protected_alive(record, path)
            if command_state is not False:
                return command_state
        if prior_boot(record):
            return False
        owner_state = alive(record.get("pid"))
        if owner_state is True:
            return True
        if not has_windows_job:
            command_state = protected_alive(record, path)
        if command_state is True:
            return True
        if owner_state is False and command_state is False:
            return False
    except (OSError, ValueError):
        pass
    return None


def acquire(path, record):
    with guard(path):
        try:
            path.mkdir()
        except FileExistsError:
            previous = owner(path)
            if previous.get("persistent") or holder_alive(path, previous) is not False:
                return False, previous
            remove(path)
            path.mkdir()
        try:
            save(path, record)
        except OSError:
            remove(path)
            raise
        return True, record


def release(path, pid, persistent):
    with guard(path):
        record = owner(path)
        if record.get("host") != host or record.get("persistent", False) != persistent:
            raise ValueError(f"锁所有权无法确认：{path.name}")
        if not persistent and record.get("pid") != pid:
            raise ValueError(f"锁已由其他进程持有：{path.name}")
        remove(path)


def describe(path, record, live=unqueried):
    pids = None
    persistent = bool(record.get("persistent"))
    if not persistent and record.get("host") == host:
        try:
            pids = protected_pids(record)
        except (OSError, ValueError):
            pass
    if pids is not None:
        record = dict(record, protected_pids=pids)
    if os.name == "nt":
        record = {key: value for key, value in record.items() if key != "boot_id"}
    if persistent:
        state = "n/a persistent=1"
    else:
        state = {True: "true", False: "false", None: "unknown"}[
            holder_alive(path, record) if live is unqueried else live]
    print(f"锁 {path.name} 持有者 alive={state}：{json.dumps(record, ensure_ascii=False)}", flush=True)
    return pids


def clear(path, force):
    with guard(path):
        if not path.is_dir():
            print(f"没有需要清理的锁：{path.name}")
            print(f"lock={path.name} cleared=0")
            return 0
        record = owner(path)
        live = None if record.get("persistent") else holder_alive(path, record)
        describe(path, record, live)
        if live is None and not record.get("persistent"):
            boot = f"开机时间 {boot_time() or '未知'}" if os.name == "nt" else f"启动标识 {boot_id() or '未知'}"
            checked = f"本机 {host}，{boot}"
            if record.get("host") == host:
                checked += "，已检查持有者 PID 及锁记录中的受保护进程"
            else:
                checked += "，无法在本机检查记录主机的进程"
            print(f"核对依据：{checked}")
        if record.get("persistent"):
            message = "持久合入事务必须通过带分支的 merge-finish.sh 处理"
        elif live is True:
            message = "锁仍有活跃进程，拒绝清理"
        elif live is None and not force:
            message = "无法确认进程已退出，请核对持有者和受保护进程后再使用 --force"
        else:
            remove(path)
            print(f"已清理锁：{path.name}")
            print(f"lock={path.name} cleared=1")
            return 0
        print(message, file=sys.stderr)
        print(f"lock={path.name} cleared=0")
        return 1


def codex_holder_pid(record, pids):
    if record.get("host") != host:
        return "unknown"
    wrapper = record.get("child_pid")
    descendants = [pid for pid in pids or [] if pid != wrapper]
    for pid in [*descendants, wrapper, record.get("pid")]:
        if alive(pid) is True:
            return pid
    return "unknown"


def wait_seconds(value):
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", value):
        raise ValueError("--wait 需要非负秒数")
    return float(value)


def wait_until_released(path, seconds):
    deadline = time.monotonic() + seconds
    while path.exists():
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            describe(path, owner(path))
            return 75
        time.sleep(min(0.1, remaining))
    return 0


def run(action, name, values):
    wait = 0
    timeout = 0
    codex_stage = None
    while values and values[0] != "--":
        if len(values) < 2:
            raise ValueError(f"锁命令选项缺少参数：{values[0]}")
        option, value = values[:2]
        if option == "--wait":
            wait = wait_seconds(value)
        elif option == "--timeout":
            timeout = wait_seconds(value)
        elif action == "_run" and option == "--codex-stage" and value:
            codex_stage = value
        else:
            raise ValueError(f"未知锁命令选项：{option}")
        values = values[2:]
    if len(values) < 2 or values[0] != "--":
        raise ValueError("用法：lock.sh run <name> [--wait <秒>] -- <命令>")
    command = values[1:]
    path = lock_path(name)
    pid = os.getpid()
    record = holder(pid, command)
    deadline = time.monotonic() + wait
    while True:
        acquired, previous = acquire(path, record)
        if acquired:
            break
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            print(f"等待锁超时：{name}", file=sys.stderr)
            pids = describe(path, previous)
            if action == "run":
                print(f"lock={name} acquired=0 exit=75")
            elif codex_stage is not None:
                protected_pid = codex_holder_pid(previous, pids)
                print(f"阶段 {codex_stage} 的 Codex 仍在运行（pid {protected_pid}），请等它结束")
                print("exit=75 reason=running")
            return 75
        time.sleep(min(0.1, remaining))

    child = None
    interrupted = None
    timed_out = False
    ready = path / f".ready.{pid}"
    launch_allowed = False

    def forward(signum):
        if os.name == "nt" or child is None:
            return
        try:
            os.killpg(child.pid, signum)
        except ProcessLookupError:
            pass

    def interrupt(signum, frame):
        nonlocal interrupted
        interrupted = signum
        forward(signum)

    for sig in (signal.SIGTERM, signal.SIGINT):
        signal.signal(sig, interrupt)
    try:
        # 子 shell 自己留在前台命令旁等待，供下次检查孤儿进程。
        child_env = os.environ.copy()
        child_env.pop("MSYS2_ARG_CONV_EXCL", None)
        child_env["CL_LOCK_ACTIVE"] = name
        child_env["CL_LOCK_OWNER_PID"] = str(pid)
        # 启动后先等待记录发布，只有持有者仍在才执行命令。
        child = subprocess.Popen(
            [bash, "-c", 'limit=$((SECONDS + 10)); while [ ! -f "$1" ]; do '
             '[ "$SECONDS" -lt "$limit" ] || exit 1; sleep .05; done; shift; "$@"; exit "$?"',
            "_", str(ready), *command], env=child_env, start_new_session=os.name != "nt"
        )
        record["child_pid"] = child.pid
        if os.name == "nt":
            record["child_created"] = windows_creation_time(child.pid)
        if interrupted is not None:
            forward(interrupted)
        with protect(child, record, path) as (keeper, stop):
            save(path, record)
            launch_allowed = True
            ready.touch()
            try:
                code = child.wait(timeout=timeout or None)
            except subprocess.TimeoutExpired:
                timed_out = True
                print(f"命令运行超过 {timeout:g} 秒，结束它的整棵进程树：{name}", file=sys.stderr, flush=True)
                stop()
                code = child.wait()
            # 包装进程退出后，仍在执行的后代继续持有锁。
            while protected_alive(record, path) is not False:
                time.sleep(0.1)
            if keeper is not None:
                keeper.wait(timeout=3)
        if interrupted is not None:
            code = 128 + interrupted
        elif timed_out:
            code = 124
        elif code < 0:
            code = 128 - code
    finally:
        confirmed_gone = False
        try:
            if child is not None and not launch_allowed and child.poll() is None:
                # 握手尚未放行时只能终止等待中的包装进程。
                child.terminate()
                child.wait()
            confirmed_gone = protected_alive(record, path) is False
        except Exception as error:
            print(f"无法核对锁 {name} 的受保护进程：{error}", file=sys.stderr)
        if confirmed_gone:
            release(path, pid, False)
        else:
            print(f"受保护进程仍在运行或无法确认结束，保留锁：{name}", file=sys.stderr)
    if not confirmed_gone and code == 0:
        code = 1
    if action == "run":
        print(f"lock={name} acquired=1 exit={code}", flush=True)
    return code


def main():
    if not args:
        raise ValueError(usage)
    action, *values = args
    if action == "_alive" and len(values) == 1:
        return {True: 0, False: 1, None: 2}[alive(int(values[0]))]
    if action == "_wait" and len(values) == 2:
        return wait_until_released(lock_path(values[0]), wait_seconds(values[1]))
    if action == "status" and len(values) <= 1:
        if values:
            path = lock_path(values[0])
            paths = [path] if path.is_dir() else []
        else:
            paths = sorted(p for p in root.iterdir() if p.is_dir() and not p.name.startswith(".")) if root.is_dir() else []
        for path in paths:
            describe(path, owner(path))
        if not paths:
            print("无持有锁")
        print(f"locks={len(paths)}")
        return 0
    root.mkdir(parents=True, exist_ok=True)
    if action in ("run", "_run") and values:
        return run(action, values[0], values[1:])
    if action == "clear" and (len(values) == 1 or values[1:] == ["--force"]):
        return clear(lock_path(values[0]), force=len(values) == 2)
    if action == "_reserve" and len(values) >= 3:
        path = lock_path(values[0])
        transaction = json.loads(values[1])
        record = holder(int(os.environ["CL_LOCK_OWNER_PID"]), values[2:], persistent=True)
        record.update(branch=transaction["branch"], stage=transaction.get("stage", ""))
        acquired, current = acquire(path, record)
        if not acquired:
            describe(path, current)
            return 75
        try:
            (path / ".transaction.tmp").write_text(json.dumps(transaction, ensure_ascii=False) + "\n",
                                                    encoding="utf-8")
            (path / ".transaction.tmp").replace(path / "transaction.json")
        except OSError:
            release(path, -1, True)
            raise
        return 0
    if action == "_release" and len(values) == 1:
        release(lock_path(values[0]), -1, True)
        return 0
    raise ValueError(usage)


try:
    sys.exit(main())
except (KeyError, ValueError, OSError) as error:
    print(f"锁操作失败：{error}", file=sys.stderr)
    sys.exit(1)
