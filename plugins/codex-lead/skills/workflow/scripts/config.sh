#!/usr/bin/env bash
# 查看或修改 codex-lead 的流程设置。
# 用法：config.sh                              显示当前生效的设置及来源
#       config.sh get <名称>                   只输出一个设置当前生效的值
#       config.sh set <名称> <值> [--project]   修改用户设置（本机所有项目）；--project 只改当前项目的 config.env
#       config.sh unset <名称> [--project]      删除该层的设置，回到下一层的值
# 名称：enabled（这个项目是否使用 codex-lead 流程，on / off，默认 off）、
#       reviewers（每轮并行的 Claude 审查员数，0–8）、review_lang（审查报告语言）、
#       review_rounds（完整返修的轮数，之后只修阻断级和真实运行中出现的失败，1–9）、
#       codex_args / codex_review_args（写代码 / 审查的 Codex 运行额外带的参数，例如 -m <模型>）、
#       review_format（代码审查报告格式，json 或 markdown）、
#       codex_timeout（单次 Codex 运行的最长分钟数，0 = 不限）
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
user_file="${CODEX_LEAD_HOME:-$HOME/.codex-lead}/settings.env"

in_repo=0
git rev-parse --git-dir >/dev/null 2>&1 && in_repo=1
project_file=""
if [ $in_repo -eq 1 ]; then
  repo="$(git worktree list --porcelain | awk '/^worktree /{print substr($0,10); exit}')"
  command -v cygpath >/dev/null 2>&1 && repo="$(cygpath -u "$repo")"
  project_file="$repo/.claude/codex-lead/config.env"
fi

var_of() {
  case "$1" in
    enabled) echo CL_ENABLED ;;
    reviewers) echo CL_REVIEWERS ;;
    review_lang) echo CL_REVIEW_LANG ;;
    review_rounds) echo CL_REVIEW_ROUNDS ;;
    review_format) echo CL_REVIEW_FORMAT ;;
    codex_args) echo CL_CODEX_ARGS ;;
    codex_review_args) echo CL_CODEX_REVIEW_ARGS ;;
    codex_timeout) echo CL_CODEX_TIMEOUT ;;
    *) echo "未知设置：$1（可用：enabled、reviewers、review_lang、review_rounds、review_format、codex_args、codex_review_args、codex_timeout）" >&2; return 1 ;;
  esac
}
validate() {
  case "$1" in
    enabled) [[ "$2" = on || "$2" = off ]] || { echo "enabled 只能是 on 或 off" >&2; return 1; } ;;
    reviewers) [[ "$2" =~ ^[0-8]$ ]] || { echo "reviewers 必须是 0–8 的整数" >&2; return 1; } ;;
    review_lang) [ -n "$2" ] || { echo "review_lang 不能为空" >&2; return 1; } ;;
    review_rounds) [[ "$2" =~ ^[1-9]$ ]] || { echo "review_rounds 必须是 1–9 的整数" >&2; return 1; } ;;
    review_format) [[ "$2" = json || "$2" = markdown ]] || { echo "review_format 只能是 json 或 markdown" >&2; return 1; } ;;
    codex_timeout) [[ "$2" =~ ^(0|[1-9][0-9]{0,3})$ ]] || { echo "codex_timeout 必须是 0–9999 的整数（分钟）" >&2; return 1; } ;;
  esac
}
# 在文件里读取某个变量（只认本插件写入的 VAR='...' 或 VAR=... 形式）
read_var() { [ -f "$2" ] && (unset "$1"; . "$2" >/dev/null 2>&1; eval "printf '%s' \"\${$1-}\"") || true; }
has_var() { [ -f "$2" ] && grep -qE "^$1=" "$2"; }

cmd="${1:-show}"
case "$cmd" in
  show|""|get)
    get_key=""
    if [ "$cmd" = get ]; then
      [ "$#" -eq 2 ] || { echo "用法：config.sh get <名称>" >&2; exit 1; }
      get_key="$(var_of "$2")" || exit 1
    fi
    if [ $in_repo -eq 1 ]; then
      # shellcheck disable=SC1091
      . "$here/env.sh"
    else
      CL_REVIEWERS=1; CL_REVIEW_LANG="Chinese (简体中文)"; CL_REVIEW_ROUNDS=2; CL_ENABLED=off; CL_REVIEW_FORMAT=json
      CL_CODEX_ARGS=""; CL_CODEX_REVIEW_ARGS=""; CL_CODEX_TIMEOUT=0
      [ -f "$user_file" ] && . "$user_file"
      CL_REVIEW_LANG="${CODEX_LEAD_REVIEW_LANG:-$CL_REVIEW_LANG}"
      CL_REVIEW_ROUNDS="${CODEX_LEAD_REVIEW_ROUNDS:-$CL_REVIEW_ROUNDS}"
      CL_ENABLED="${CODEX_LEAD_ENABLED:-$CL_ENABLED}"
    fi
    src() {
      local var="$1"
      if [ "$var" = CL_REVIEW_LANG ] && [ -n "${CODEX_LEAD_REVIEW_LANG:-}" ]; then echo "环境变量 CODEX_LEAD_REVIEW_LANG"; return; fi
      if [ "$var" = CL_REVIEW_ROUNDS ] && [ -n "${CODEX_LEAD_REVIEW_ROUNDS:-}" ]; then echo "环境变量 CODEX_LEAD_REVIEW_ROUNDS"; return; fi
      if [ "$var" = CL_ENABLED ] && [ -n "${CODEX_LEAD_ENABLED:-}" ]; then echo "环境变量 CODEX_LEAD_ENABLED"; return; fi
      local local_file="${project_file%/config.env}/local.env"
      if [ -n "$project_file" ] && has_var "$var" "$local_file"; then echo "本机 $local_file"; return; fi
      if [ -n "$project_file" ] && has_var "$var" "$project_file"; then echo "项目 $project_file"; return; fi
      if has_var "$var" "$user_file"; then echo "用户 $user_file"; return; fi
      echo "默认"
    }
    if [ -n "$get_key" ]; then eval "printf '%s\n' \"\${$get_key}\""; exit 0; fi
    echo "enabled      = $CL_ENABLED    （这个项目是否使用 codex-lead 流程；来源：$(src CL_ENABLED)）"
    echo "reviewers    = $CL_REVIEWERS    （每轮除 Codex 外并行的 Claude 审查员；来源：$(src CL_REVIEWERS)）"
    echo "review_lang  = $CL_REVIEW_LANG    （来源：$(src CL_REVIEW_LANG)）"
    echo "review_rounds = $CL_REVIEW_ROUNDS    （完整返修的轮数，之后只修阻断级和真实运行中的失败；来源：$(src CL_REVIEW_ROUNDS)）"
    echo "review_format = $CL_REVIEW_FORMAT    （代码审查报告格式：json 或 markdown；来源：$(src CL_REVIEW_FORMAT)）"
    echo "codex_args   = ${CL_CODEX_ARGS:-（无）}    （写代码的 Codex 运行额外带的参数；来源：$(src CL_CODEX_ARGS)）"
    echo "codex_review_args = ${CL_CODEX_REVIEW_ARGS:-（无）}    （审查的 Codex 运行额外带的参数；来源：$(src CL_CODEX_REVIEW_ARGS)）"
    echo "codex_timeout = $CL_CODEX_TIMEOUT    （单次 Codex 运行的最长分钟数，0 = 不限；来源：$(src CL_CODEX_TIMEOUT)）"
    echo "codex 子代理 = 最多 3（固定）"
    if [ $in_repo -eq 1 ]; then
      echo "项目配置     = $( [ -f "$project_file" ] && echo "$project_file" || echo "(无，运行 /codex-lead:init 生成)")"
      echo "worktree 根  = $CL_WT_ROOT"
    else
      echo "(当前目录不在 git 仓库里，只显示用户设置)"
    fi
    ;;
  set|unset)
    shift
    key="${1:-}"; [ -n "$key" ] || { echo "用法：config.sh $cmd <名称> ..." >&2; exit 1; }
    var="$(var_of "$key")" || exit 1; shift
    value=""
    if [ "$cmd" = set ]; then
      [ $# -ge 1 ] || { echo "用法：config.sh set <名称> <值> [--project]" >&2; exit 1; }
      value="$1"; shift
      validate "$key" "$value" || exit 1
    elif [[ "$#" != 0 && ( "$#" != 1 || "${1:-}" != --project ) ]]; then
      echo "用法：config.sh unset <名称> [--project]" >&2
      exit 1
    fi
    file="$user_file"
    if [ "${1:-}" = --project ]; then
      [ -n "$project_file" ] || { echo "当前目录不在 git 仓库里，不能用 --project" >&2; exit 1; }
      file="$project_file"
    fi
    mkdir -p "$(dirname "$file")"; touch "$file"
    tmp="$file.tmp.$$"
    grep -vE "^$var=" "$file" >"$tmp" || true
    if [ "$cmd" = set ]; then
      esc="${value//\'/\'\\\'\'}"
      printf "%s='%s'\n" "$var" "$esc" >>"$tmp"
    fi
    mv "$tmp" "$file"
    [ "$cmd" = set ] && echo "已设置 $key = $value（$file）" || echo "已删除 $key（$file）"
    ;;
  *) echo "未知命令：$cmd（可用：show、set、unset）" >&2; exit 1 ;;
esac
