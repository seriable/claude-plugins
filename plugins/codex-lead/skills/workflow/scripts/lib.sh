#!/usr/bin/env bash
# 由工作流脚本 source。

cl_python() {
  local candidate
  for candidate in python python3; do
    if command -v "$candidate" >/dev/null 2>&1 &&
       "$candidate" -c 'import sys; sys.exit(sys.version_info[:2] < (3, 7) or sys.version_info.major != 3)' >/dev/null 2>&1; then
      CL_PYTHON="$candidate"
      return
    fi
  done
  echo "需要 Python 3.7 或更高的 3.x 版本（python 或 python3）" >&2
  return 1
}

cl_py() {
  [ -n "${CL_PYTHON:-}" ] || cl_python || return 1
  PYTHONIOENCODING=utf-8 "$CL_PYTHON" "$@"
}

cl_shell_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -u -- "$1"
  else printf '%s\n' "$1"
  fi
}

cl_native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -am -- "$1"
  else printf '%s\n' "$1"
  fi
}

cl_worktree_path() {
  case "$1" in
    /*|?:[\\/]*) cl_shell_path "$1" ;;
    *) printf '%s\n' "$CL_WT_ROOT/$1" ;;
  esac
}

cl_summary() {
  local item separator=
  for item in "$@"; do
    # 保留每个字段为一个以空格分隔的 token。
    item="${item//%/%25}"
    item="${item// /%20}"
    item="${item//$'\n'/%0A}"
    item="${item//$'\r'/%0D}"
    item="${item//$'\t'/%09}"
    printf '%s%s' "$separator" "$item"
    separator=' '
  done
  printf '\n'
}

# 把设置里的参数串按空白拆成数组 CL_ARGV（不做 shell 展开，参数本身不能含空格）。
cl_split_args() {
  CL_ARGV=()
  if [ -n "${1// /}" ]; then read -r -a CL_ARGV <<<"$1"; fi
}

# 运行 Codex。CL_CODEX_TIMEOUT（分钟）大于 0 时由 lock.sh 看住整棵进程树，超时即结束，退出码 124。
cl_codex() { # <看护锁名> <codex 参数...>
  local watch="$1"
  shift
  if [[ "${CL_CODEX_TIMEOUT:-0}" =~ ^[1-9][0-9]*$ ]]; then
    bash "$CL_SKILL_DIR/scripts/lock.sh" _run "$watch" --timeout "$((CL_CODEX_TIMEOUT * 60))" -- codex "$@"
  else
    codex "$@"
  fi
}

# Codex 日志末尾 "tokens used" 下一行的数字；没有则为 0。
cl_tokens() {
  local value
  value="$(grep -a -A1 -E '^tokens used' "$1" 2>/dev/null | tail -n 1 | tr -d ', \r')" || true
  case "$value" in ''|*[!0-9]*) value=0 ;; esac
  printf '%s\n' "$value"
}

cl_json() {
  MSYS2_ARG_CONV_EXCL='*' cl_py -c 'import json, sys; print(json.dumps(sys.argv[1], ensure_ascii=False))' "$1"
}

cl_json_get() {
  MSYS2_ARG_CONV_EXCL='*' cl_py -c 'import json, sys; print(json.dumps(json.load(sys.stdin)[sys.argv[1]], ensure_ascii=False))' "$1"
}

cl_stage_name() {
  case "$1" in
    ''|.*|*/*|*\\*|*:*|*$'\n'*|*$'\r'*|*$'\t'*)
      echo "无效的阶段名称：$1" >&2
      return 1 ;;
  esac
}

cl_state_get() {
  bash "$CL_SKILL_DIR/scripts/state.sh" _get "$@"
}

# cl_state_op <事务名> <stage> [参数...]：在阶段锁内执行 scripts/ops/<事务名>.py。
cl_state_op() {
  bash "$CL_SKILL_DIR/scripts/state.sh" _op "$@"
}

cl_resolve_stage() {
  bash "$CL_SKILL_DIR/scripts/state.sh" _resolve "$1" "$(cl_native_path "$2")"
}
