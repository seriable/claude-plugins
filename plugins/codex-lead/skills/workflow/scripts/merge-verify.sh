#!/usr/bin/env bash
# 用法：merge-verify.sh [--wait <秒>] <branch> | --resume [<branch>]
set -euo pipefail
scripts="$(dirname "${BASH_SOURCE[0]}")"
. "$scripts/env.sh"
. "$scripts/lib.sh"

cl_python
paths=("$scripts/merge.py" "$CL_REPO" "$CL_RUNS" "$CL_LOCKS" "$BASH")
if command -v cygpath >/dev/null 2>&1; then
  native="$(cygpath -am -- "${paths[@]}")"
  paths=()
  while IFS= read -r path; do paths+=("$path"); done <<<"$native"
fi
MSYS2_ARG_CONV_EXCL='*' PYTHONIOENCODING=utf-8 \
  exec "$CL_PYTHON" -B "${paths[0]}" verify "${paths[@]:1}" "$@"
