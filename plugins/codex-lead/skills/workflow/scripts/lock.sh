#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

locks="${CL_LOCKS:-${CODEX_LEAD_HOME:-$HOME/.codex-lead}/locks}"
locks="$(cl_native_path "$locks")"
bash_path="$(cl_native_path "$BASH")"

# 锁的实现在 lock.py。Windows 上用原生 PID 检查进程。保留命令的原始参数和标准输入。
lock_py="$(cl_native_path "$(dirname "$0")/lock.py")"
case "$OSTYPE" in
  msys*|cygwin*) MSYS2_ARG_CONV_EXCL='*' cl_py "$lock_py" "$locks" "$bash_path" "$@" ;;
  *)
    # Unix 前台进程组直接向监督进程发送信号，并等待其完成收尾。
    cl_python
    PYTHONIOENCODING=utf-8 exec "$CL_PYTHON" "$lock_py" "$locks" "$bash_path" "$@"
    ;;
esac
