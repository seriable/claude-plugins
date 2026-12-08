#!/usr/bin/env bash
# 每个测试在自己的临时项目中执行，PATH 最前面始终是假 Codex。
set -euo pipefail

TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_SCRIPTS="$TEST_ROOT/plugins/codex-lead/skills/workflow/scripts"
. "$TEST_SCRIPTS/lib.sh"

test_repo() {
  local tmp_parent="${TMPDIR:-${TEMP:-/tmp}}"
  tmp_parent="$(cl_shell_path "$tmp_parent")"
  TEST_TMP="$(mktemp -d "$tmp_parent/codex-lead 中文 test.XXXXXXXX")"
  trap test_cleanup EXIT
  TEST_REPO="$TEST_TMP/项目 repo"
  export CODEX_LEAD_HOME="$TEST_TMP/配置 home"
  export CODEX_HOME="$TEST_TMP/codex config"
  export CODEX_LEAD_WT_ROOT="$TEST_TMP/工作树 root"
  TEST_RUNS="$CODEX_LEAD_WT_ROOT/_runs"
  # 流程按项目开启、默认关闭；测试项目统一开启，开关本身在 test-config.sh 里测。
  export CODEX_LEAD_ENABLED=on
  export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$TEST_TMP/gitconfig"
  mkdir -p "$TEST_REPO" "$TEST_TMP/bin" "$CODEX_LEAD_HOME" "$CODEX_HOME"
  export PATH="$TEST_TMP/bin:$PATH"
  export TEST_FAKE_CODEX_EXIT=0 TEST_FAKE_CODEX_BODY=: TEST_FAKE_CODEX_CAPTURE="$TEST_TMP/prompt.md"
  export TEST_FAKE_CODEX_START_EXIT=0 TEST_FAKE_CODEX_REPORT='fake codex result'
  cat >"$TEST_TMP/bin/codex" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
if [ -n "${TEST_FAKE_CODEX_ARGS:-}" ]; then printf '%s\n' "$*" >"$TEST_FAKE_CODEX_ARGS"; fi
out=
while [ "$#" -gt 0 ]; do
  case "$1" in -o) out="$2"; shift ;; esac
  shift
done
cat >"$TEST_FAKE_CODEX_CAPTURE"
if [ "$TEST_FAKE_CODEX_START_EXIT" -ne 0 ]; then exit "$TEST_FAKE_CODEX_START_EXIT"; fi
printf 'session id: 12345678-1234-1234-1234-123456789abc\n'
bash -c "$TEST_FAKE_CODEX_BODY"
if [ -n "$out" ]; then printf '%s\n' "$TEST_FAKE_CODEX_REPORT" >"$out"; fi
exit "$TEST_FAKE_CODEX_EXIT"
FAKE
  chmod +x "$TEST_TMP/bin/codex"
  cd "$TEST_REPO"
  git init -q -b main
  git config user.name local
  git config user.email local@localhost
  git config core.autocrlf false
  printf 'base\n' >base.txt
  git add base.txt
  git commit -qm init
}

test_cleanup() {
  cd "$TEST_ROOT"
  rm -rf -- "$TEST_TMP"
}

cl() {
  local script="$1"
  shift
  bash "$TEST_SCRIPTS/$script.sh" "$@"
}

assert_eq() {
  if [ "$1" != "$2" ]; then
    printf 'expected <%s>, got <%s>\n' "$1" "$2" >&2
    return 1
  fi
}

assert_contains() {
  if [[ "$1" != *"$2"* ]]; then
    printf 'expected <%s> in <%s>\n' "$2" "$1" >&2
    return 1
  fi
}

test_stage() {
  local stage="${1:-stage}"
  cl new-worktree "codex/$stage" "$stage" --stage "$stage"
}
