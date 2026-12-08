#!/usr/bin/env bash
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

usage() {
  echo "用法：new-worktree.sh <branch> <dir-name> [--stage <名称>] [--feature <f>] [--depends <a,b>]" >&2
  exit 1
}

[[ "$#" -ge 2 ]] || usage
branch="$1"
dir="$CL_WT_ROOT/$2"
stage="$2"
explicit_stage=0
feature=
depends=
shift 2
while [[ "$#" -gt 0 ]]; do
  [[ "$#" -ge 2 ]] || usage
  case "$1" in
    --stage) stage="$2"; explicit_stage=1 ;;
    --feature) feature="$2" ;;
    --depends) depends="$2" ;;
    *) usage ;;
  esac
  shift 2
done

# 开新阶段是唯一的硬闸门：没开启的项目起不了新阶段，已有阶段的查看、续做和合入不受影响。
if [[ "$CL_ENABLED" != on ]]; then
  echo "这个项目没有开启 codex-lead（enabled=$CL_ENABLED）。开启：/codex-lead:on，或 config.sh set enabled on --project" >&2
  cl_summary "stage=" "enabled=$CL_ENABLED"
  exit 78
fi

mkdir -p "$CL_RUNS"
if [[ "$explicit_stage" = 0 ]] && ! cl_stage_name "$stage" 2>/dev/null; then
  # 旧调用可以使用多层目录名。需要阶段索引时可显式传入 --stage。
  [[ -z "$feature" && -z "$depends" ]] || usage
  stage=
  git -C "$CL_REPO" worktree add -q -b "$branch" "$dir" "$CL_BASE_BRANCH"
else
  cl_stage_name "$stage"
  cl_state_op worktree-create "$stage" "$branch" "$(cl_native_path "$dir")" "$feature" "$depends" \
    "$(cl_native_path "$CL_REPO")" "$CL_BASE_BRANCH"
fi

cd "$dir"
if [[ -n "$CL_INSTALL" ]]; then
  bash -c "$CL_INSTALL" >/dev/null 2>&1 && echo "已安装依赖" || echo "依赖安装失败：$CL_INSTALL"
fi
if [[ -n "$CL_POST_WORKTREE" ]]; then
  bash -c "$CL_POST_WORKTREE" >/dev/null 2>&1 && echo "工作树准备完成" || echo "额外准备失败：$CL_POST_WORKTREE"
fi
echo "已创建工作树 $dir，分支 $branch（基于 $CL_BASE_BRANCH）"
echo "运行目录 $CL_RUNS"
cl_summary "stage=$stage" "worktree=$(cl_native_path "$dir")" "branch=$branch"
