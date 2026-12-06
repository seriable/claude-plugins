#!/usr/bin/env bash
# 被其他脚本 source：找到当前项目、读项目配置、补全默认命令。不写死任何电脑或项目的目录。
#
# 配置优先级（后者覆盖前者）：
#   1. 自动识别（按项目里的 lock 文件 / 构建文件猜命令）和内置默认值
#   2. 用户设置   ~/.codex-lead/settings.env              （本机所有项目共用，/codex-lead:config 修改）
#   3. 项目配置   <仓库>/.claude/codex-lead/config.env   （随仓库提交）
#   4. 本机配置   <仓库>/.claude/codex-lead/local.env    （不提交，setup.sh --wt-root 生成）
#   5. 环境变量   CODEX_LEAD_WT_ROOT、CODEX_LEAD_BROWSER、CODEX_LEAD_REVIEW_LANG、CODEX_LEAD_REVIEW_ROUNDS 等
#
# 流程设置（用户设置或项目配置里都可以写）：
#   CL_REVIEWERS     每轮审查除 Codex 外并行开几个 Claude 审查员（0 = 只有主控自己审；默认 1）
#   CL_REVIEW_LANG   审查报告语言（默认 简体中文）
#   CL_REVIEW_ROUNDS 完整返修的轮数（默认 2）；之后的轮次只修阻断级和真实运行中出现的失败
#
# 项目配置可设置的变量（留空 = 跳过该步骤）：
#   CL_BASE_BRANCH   新分支从哪个分支切出（默认 main / master，按仓库自动判断）
#   CL_INSTALL       安装依赖
#   CL_TYPECHECK     类型检查 / 编译检查
#   CL_FORMAT        格式检查
#   CL_TEST          全量测试（应在第一个失败后继续跑完，方便统计）
#   CL_RERUN         首次全量测试失败后执行一次的命令
#   CL_POST_WORKTREE 新 worktree 装完依赖后额外执行的命令（可选）
#   CL_NOTES_FILE    记录实现偏差的笔记文件（可选，写进任务说明）

CL_SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# 主仓库根目录 = git worktree 列表的第一项（在任意 worktree 里调用都指向主仓库）
CL_REPO="$(git worktree list --porcelain 2>/dev/null | awk '/^worktree /{print substr($0,10); exit}')"
if [ -z "$CL_REPO" ]; then echo "codex-lead: 当前目录不在 git 仓库里，请先 cd 到项目" >&2; exit 1; fi
if command -v cygpath >/dev/null 2>&1; then CL_REPO="$(cygpath -u "$CL_REPO")"; fi
CL_PROJECT_DIR="$CL_REPO/.claude/codex-lead"

# ---- 1. 自动识别 -------------------------------------------------------------
cl_has_script() { # 根 package.json 里是否有某个 npm script
  [ -f "$CL_REPO/package.json" ] &&
    node -e "const s=require(process.argv[1]).scripts||{};process.exit(s[process.argv[2]]?0:1)" \
      "$CL_REPO/package.json" "$1" >/dev/null 2>&1
}
cl_detect() {
  CL_KIND="unknown"
  if [ -f "$CL_REPO/package.json" ]; then
    local pm=npm
    [ -f "$CL_REPO/pnpm-lock.yaml" ] && pm=pnpm
    [ -f "$CL_REPO/yarn.lock" ] && pm=yarn
    CL_KIND="node/$pm"
    case $pm in
      pnpm) CL_INSTALL="pnpm install --frozen-lockfile --offline || pnpm install --frozen-lockfile"
            if [ -f "$CL_REPO/pnpm-workspace.yaml" ]; then CL_TEST="pnpm -r --no-bail --if-present test"; else CL_TEST="pnpm test"; fi ;;
      yarn) CL_INSTALL="yarn install --frozen-lockfile"; CL_TEST="yarn test" ;;
      npm)  if [ -f "$CL_REPO/package-lock.json" ]; then CL_INSTALL="npm ci"; else CL_INSTALL="npm install"; fi
            CL_TEST="npm test --workspaces --if-present --include-workspace-root" ;;
    esac
    cl_has_script test || { [ -f "$CL_REPO/pnpm-workspace.yaml" ] || CL_TEST=""; }
    CL_TYPECHECK=""; CL_FORMAT=""
    cl_has_script typecheck && CL_TYPECHECK="$pm run typecheck"
    if cl_has_script format:check; then CL_FORMAT="$pm run format:check"
    elif cl_has_script lint; then CL_FORMAT="$pm run lint"; fi
  elif [ -f "$CL_REPO/Cargo.toml" ]; then
    CL_KIND="rust"; CL_INSTALL="cargo fetch"; CL_TYPECHECK="cargo check --all-targets"
    CL_FORMAT="cargo fmt --all -- --check"; CL_TEST="cargo test --no-fail-fast"
  elif [ -f "$CL_REPO/go.mod" ]; then
    CL_KIND="go"; CL_INSTALL="go mod download"; CL_TYPECHECK="go vet ./..."
    CL_FORMAT='test -z "$(gofmt -l .)"'; CL_TEST="go test ./..."
  elif [ -f "$CL_REPO/pyproject.toml" ] || [ -f "$CL_REPO/requirements.txt" ] || [ -f "$CL_REPO/setup.py" ]; then
    CL_KIND="python"; CL_INSTALL=""; CL_TYPECHECK=""; CL_FORMAT=""; CL_TEST="python -m pytest"
  else
    CL_INSTALL=""; CL_TYPECHECK=""; CL_FORMAT=""; CL_TEST=""
  fi
  CL_RERUN=""; CL_POST_WORKTREE=""; CL_NOTES_FILE=""
  CL_BASE_BRANCH="$(git -C "$CL_REPO" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')" || true
  if [ -z "$CL_BASE_BRANCH" ]; then
    if git -C "$CL_REPO" show-ref --verify --quiet refs/heads/main; then CL_BASE_BRANCH=main
    elif git -C "$CL_REPO" show-ref --verify --quiet refs/heads/master; then CL_BASE_BRANCH=master
    else CL_BASE_BRANCH="$(git -C "$CL_REPO" branch --show-current)"; fi
  fi
}
cl_detect

# ---- 2. 用户设置 -------------------------------------------------------------
CL_REVIEWERS=1
CL_REVIEW_LANG="Chinese (简体中文)"
CL_REVIEW_ROUNDS=2
CL_USER_DIR="${CODEX_LEAD_HOME:-$HOME/.codex-lead}"
if command -v cygpath >/dev/null 2>&1; then CL_USER_DIR="$(cygpath -u "$CL_USER_DIR")"; fi
CL_USER_SETTINGS="$CL_USER_DIR/settings.env"
if [ -f "$CL_USER_SETTINGS" ]; then . "$CL_USER_SETTINGS"; fi

# ---- 3/4. 项目配置、本机配置 -------------------------------------------------
CL_HAS_PROJECT_CONFIG=0
if [ -f "$CL_PROJECT_DIR/config.env" ]; then CL_HAS_PROJECT_CONFIG=1; . "$CL_PROJECT_DIR/config.env"; fi
if [ -f "$CL_PROJECT_DIR/local.env" ]; then . "$CL_PROJECT_DIR/local.env"; fi

CL_REVIEW_LANG="${CODEX_LEAD_REVIEW_LANG:-$CL_REVIEW_LANG}"
CL_REVIEW_ROUNDS="${CODEX_LEAD_REVIEW_ROUNDS:-$CL_REVIEW_ROUNDS}"

# ---- 5. worktree 根目录 ------------------------------------------------------
# 默认放在主仓库旁边的 <仓库名>-wt（避免与主仓库互相包含）。路径含中文时可设 CODEX_LEAD_WT_ROOT 用纯英文路径。
CL_WT_ROOT="${CODEX_LEAD_WT_ROOT:-$(dirname "$CL_REPO")/$(basename "$CL_REPO")-wt}"
if command -v cygpath >/dev/null 2>&1; then CL_WT_ROOT="$(cygpath -u "$CL_WT_ROOT")"; fi
case "$CL_WT_ROOT" in /*) ;; *) CL_WT_ROOT="$CL_REPO/$CL_WT_ROOT" ;; esac
CL_RUNS="$CL_WT_ROOT/_runs"
CL_LOCKS="$CL_USER_DIR/locks"

# 提交身份：优先用本机 git 配置；没有配置时用仓库历史里的身份
CL_GIT_ID=()
if [ -z "$(git -C "$CL_REPO" config user.email 2>/dev/null)" ]; then
  _n="$(git -C "$CL_REPO" log -1 --format=%an 2>/dev/null)"; _e="$(git -C "$CL_REPO" log -1 --format=%ae 2>/dev/null)"
  CL_GIT_ID=(-c "user.name=${_n:-codex-lead}" -c "user.email=${_e:-codex-lead@localhost}")
fi

# 浏览器（只有项目需要浏览器测试时才用）：环境变量优先，其次常见安装位置
cl_find_browser() {
  if [ -n "${CODEX_LEAD_BROWSER:-}" ]; then echo "$CODEX_LEAD_BROWSER"; return; fi
  local c
  for c in \
    "/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe" \
    "/c/Program Files/Microsoft/Edge/Application/msedge.exe" \
    "/c/Program Files/Google/Chrome/Application/chrome.exe" \
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
    "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge" \
    /usr/bin/google-chrome /usr/bin/chromium /usr/bin/chromium-browser /usr/bin/microsoft-edge; do
    if [ -x "$c" ] || [ -f "$c" ]; then
      if command -v cygpath >/dev/null 2>&1; then cygpath -w "$c"; else echo "$c"; fi
      return
    fi
  done
}
