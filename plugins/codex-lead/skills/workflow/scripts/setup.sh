#!/usr/bin/env bash
# 在项目目录里运行。检查依赖、显示识别到的命令；可选初始化项目配置、配置 Codex。
# 用法：setup.sh [--check]       只检查，不改任何东西
#       setup.sh --init          在项目里生成 .claude/codex-lead/（config.env、project.md、.gitignore），已存在的文件不覆盖
#       setup.sh --apply         在 ~/.codex/config.toml 中开启子代理（先备份）。每台电脑一次
#       setup.sh --wt-root <dir> 本项目在本机的 worktree 根目录，写入 .claude/codex-lead/local.env（不提交）
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
apply=0; init=0; check_only=0; wtroot=""
while [ $# -gt 0 ]; do
  case "$1" in
    --apply) apply=1; shift ;;
    --init) init=1; shift ;;
    --check) check_only=1; shift ;;
    --wt-root) [ "$#" -ge 2 ] || { echo "--wt-root 需要目录" >&2; exit 1; }; wtroot="$2"; shift 2 ;;
    *) echo "未知选项：$1" >&2; exit 1 ;;
  esac
done
if [[ "$check_only" = 1 && ( "$apply" = 1 || "$init" = 1 || -n "$wtroot" ) ]]; then
  echo "--check 仅用于检查，不能与写入选项合用" >&2
  exit 1
fi
. "$here/env.sh"
. "$here/lib.sh"

# 单引号写出变量，source 时原样还原（值里的单引号转义成 '\''）
q() { local v="${2//\'/\'\\\'\'}"; printf "%s='%s'\n" "$1" "$v"; }
if [ $init -eq 1 ] || [ -n "$wtroot" ]; then
  mkdir -p "$CL_PROJECT_DIR" || exit 1
  [ -f "$CL_PROJECT_DIR/.gitignore" ] || printf 'local.env\n' >"$CL_PROJECT_DIR/.gitignore"
fi
if [ -n "$wtroot" ]; then
  q CODEX_LEAD_WT_ROOT "$wtroot" >"$CL_PROJECT_DIR/local.env" || exit 1
  echo "已写入 $CL_PROJECT_DIR/local.env"
fi
if [ "$init" -eq 1 ]; then
  if [ -f "$CL_PROJECT_DIR/config.env" ]; then echo "保留现有 config.env"; else
    {
      echo "# codex-lead 项目配置（随仓库提交）。留空 = 跳过该步骤。由 setup.sh --init 按项目自动识别生成（$CL_KIND），请核对。"
      q CL_ENABLED on
      q CL_BASE_BRANCH "$CL_BASE_BRANCH"
      q CL_INSTALL "$CL_INSTALL"
      q CL_TYPECHECK "$CL_TYPECHECK"
      q CL_FORMAT "$CL_FORMAT"
      q CL_TEST "$CL_TEST"
      q CL_RERUN ""
      q CL_POST_WORKTREE ""
      q CL_NOTES_FILE ""
    } >"$CL_PROJECT_DIR/config.env" || exit 1
    echo "已写入 $CL_PROJECT_DIR/config.env"
  fi
  if [ -f "$CL_PROJECT_DIR/project.md" ]; then echo "保留现有 project.md"; else
    cp "$here/../templates/project.md" "$CL_PROJECT_DIR/project.md" || exit 1
    echo "已写入 $CL_PROJECT_DIR/project.md（请按项目填写）"
  fi
fi
# 刚写入的配置要重新读一遍，下面显示的才是最终生效的值
if [ $init -eq 1 ] || [ -n "$wtroot" ]; then . "$here/env.sh"; fi

ok=1
check() { if eval "$2" >/dev/null 2>&1; then echo "可用  $1"; else echo "缺少  $1 — $3"; ok=0; fi; }
check "git"       "command -v git"   "安装 Git（Windows 用 Git for Windows，自带 Git Bash）"
check "codex CLI" "command -v codex" "npm i -g @openai/codex，然后 codex login 或配置模型提供方"
check "python"    "cl_python" "安装 Python 3"
case "$CL_KIND" in
  node/*) check "node" "command -v node" "安装 Node.js"
          [ "$CL_KIND" = node/pnpm ] && check "pnpm" "command -v pnpm" "npm i -g pnpm（或 corepack enable）"
          [ "$CL_KIND" = node/yarn ] && check "yarn" "command -v yarn" "corepack enable" ;;
  rust)   check "cargo" "command -v cargo" "安装 Rust（rustup）" ;;
  go)     check "go" "command -v go" "安装 Go" ;;
  python) check "pytest" "python -m pytest --version || python3 -m pytest --version" "pip install pytest" ;;
esac
echo "仓库：       $CL_REPO"
echo "项目类型：   $CL_KIND"
echo "项目配置：   $( [ "$CL_HAS_PROJECT_CONFIG" -eq 1 ] && echo "$CL_PROJECT_DIR/config.env" || echo "（无，运行 setup.sh --init 生成）")"
echo "基线分支：   $CL_BASE_BRANCH"
echo "安装：       ${CL_INSTALL:-（跳过）}"
echo "类型检查：   ${CL_TYPECHECK:-（跳过）}"
echo "格式检查：   ${CL_FORMAT:-（跳过）}"
echo "全量测试：   ${CL_TEST:-（跳过）}"
echo "重跑全量：   ${CL_RERUN:-（跳过）}"
echo "笔记文件：   ${CL_NOTES_FILE:-（无）}"
echo "工作树根：   $CL_WT_ROOT"
echo "Git 身份：   $( [ -z "${CL_GIT_ID[*]:-}" ] && git -C "$CL_REPO" config user.email || echo "${CL_GIT_ID[*]:-}")"
browser="$(cl_find_browser)"; echo "浏览器：     ${browser:-（未找到；项目需要时设置 CODEX_LEAD_BROWSER）}"

cfg="${CODEX_HOME:-$HOME/.codex}/config.toml"
if ! cl_py "$(cl_native_path "$here/setup-config.py")" "$(cl_native_path "$cfg")" "$apply"; then
  ok=0
fi
if [ ! -f "$cfg" ] && [ "$apply" -eq 0 ]; then
  echo "未找到 $cfg，请运行 setup.sh --apply"
fi
if [ "$ok" -eq 1 ]; then
  echo "环境检查通过"
  cl_summary "ok=1"
else
  echo "环境检查失败，见上列缺项"
  cl_summary "ok=0"
  exit 1
fi
