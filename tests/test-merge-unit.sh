#!/usr/bin/env bash
printf 'CL-T31 合入失败计数和命令行参数解析\n'
. "$(dirname "$0")/lib.sh"

cl_py -B - "$(cl_native_path "$TEST_SCRIPTS")" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
from merge import (FINISH_USAGE, VERIFY_USAGE, FinishArgs, VerifyArgs,
                   count_failures, parse_finish, parse_verify)


def assert_cases(function, cases):
    for args, expected in cases:
        actual = function(*args)
        assert actual == expected, (args, expected, actual)


def assert_rejections(parser, usage, cases):
    for args in cases:
        try:
            parser(args)
        except ValueError as error:
            assert str(error) == usage, (args, str(error))
        else:
            raise AssertionError(f"accepted invalid arguments: {args!r}")


assert_cases(count_failures, [
    (("Test Files  1 failed\n     Tests  \x1b[31;1m3 failed\x1b[0m | 4 passed\n", 1), 3),
    (("Test Suites: 2 failed, 1 passed\nTests: 5 failed, 6 passed, 11 total\n", 1), 5),
    (("\x1b[31m===== 2 failed, 7 passed in 0.40s =====\x1b[0m\n", 1), 2),
    (("test result: FAILED. 3 passed; 2 failed; 0 ignored\n"
      "test result: FAILED. 1 passed; 1 failed; 0 ignored\n", 101), 3),
    (("--- FAIL: TestA (0.00s)\n    --- FAIL: TestA/sub (0.00s)\nFAIL\tmodule/a\n", 1), 2),
    (("Tests: 2 failed\n===== 4 failed, 3 passed =====\n", 1), 4),
    (("Tests: 9 failed\n", 0), 0),
    (("Test Suites: 1 failed\npanic: exit status 2\n", 2), "unknown"),
    (("test result: ok. 2 passed; 0 failed; 0 ignored\n", 1), "unknown"),
    (("", 1), "unknown"),
])

assert_cases(parse_verify, [
    ((["codex/阶段"],), VerifyArgs("codex/阶段", False, 0)),
    ((["--wait", "0.125", "codex/阶段"],), VerifyArgs("codex/阶段", False, 0.125)),
    ((["codex/阶段", "--wait", "3"],), VerifyArgs("codex/阶段", False, 3)),
    ((["--resume"],), VerifyArgs("", True, 0)),
    ((["--resume", "codex/阶段"],), VerifyArgs("codex/阶段", True, 0)),
    ((["codex/阶段", "--wait", "3", "--resume", "--wait", "4.5"],),
     VerifyArgs("codex/阶段", True, 4.5)),
])
assert_rejections(parse_verify, VERIFY_USAGE, [
    [], [""], ["--wait", "1"], ["--wait"], ["--wait", "", "branch"],
    ["--wait", "-1", "branch"], ["--wait", "+1", "branch"],
    ["--wait", ".5", "branch"], ["--wait", "1.", "branch"], ["--wait", "1e2", "branch"],
    ["--wait", " 2", "branch"], ["--wait", "１", "branch"], ["--wait", "--resume"],
    ["--resume", "--resume"], ["--resume", ""], ["branch", "extra"],
    ["--resume", "branch", "extra"], ["--branch", "branch"], ["--", "branch"], ["-b"],
])

assert_cases(parse_finish, [
    ((["abort"],), FinishArgs("abort", "", "", "")),
    ((["abort", "codex/阶段"],), FinishArgs("abort", "", "codex/阶段", "")),
    ((["abort", "--branch", "codex/阶段"],), FinishArgs("abort", "", "codex/阶段", "")),
    ((["commit", "阶段 内容"],), FinishArgs("commit", "阶段 内容", "", "")),
    ((["commit", "msg", "branch"],), FinishArgs("commit", "msg", "branch", "")),
    ((["commit", "msg", "--branch", "branch"],), FinishArgs("commit", "msg", "branch", "")),
    ((["commit", "msg", "branch", "--approve-rerun", " 原因\n证据 "],),
     FinishArgs("commit", "msg", "branch", " 原因\n证据 ")),
    ((["commit", "msg", "--approve-rerun", "reason", "--branch", "branch"],),
     FinishArgs("commit", "msg", "branch", "reason")),
    ((["commit", "msg", "--approve-rerun", "reason"],), FinishArgs("commit", "msg", "", "reason")),
    ((["commit", "--message", "--approve-rerun", "-reason"],),
     FinishArgs("commit", "--message", "", "-reason")),
    ((["commit", " "],), FinishArgs("commit", " ", "", "")),
])
assert_rejections(parse_finish, FINISH_USAGE, [
    [], [""], ["resume"], ["--commit", "msg"], ["commit"], ["commit", ""],
    ["abort", ""], ["abort", "--branch"], ["abort", "--branch", ""],
    ["abort", "--branch", "-other"], ["abort", "one", "two"], ["abort", "one", "--branch", "two"],
    ["abort", "--branch", "one", "two"], ["abort", "--branch", "one", "--branch", "two"],
    ["abort", "--approve-rerun", "reason"], ["abort", "--other"], ["abort", "--", "one"],
    ["commit", "msg", "--approve-rerun"], ["commit", "msg", "--approve-rerun", ""],
    ["commit", "msg", "--approve-rerun", " \t\r\n\v\f"],
    ["commit", "msg", "--approve-rerun", "one", "--approve-rerun", "two"],
])
PY

unset PYTHONDONTWRITEBYTECODE
test_repo

if command -v cygpath >/dev/null 2>&1; then
  code=0
  usage="$(bash "$(cygpath -w -- "$TEST_SCRIPTS/merge-verify.sh")" 2>&1)" || code=$?
  assert_eq 1 "$code"
  assert_eq '用法：merge-verify.sh [--wait <秒>] <branch> | --resume [<branch>]' "$usage"
  code=0
  usage="$(bash "$(cygpath -w -- "$TEST_SCRIPTS/merge-finish.sh")" 2>&1)" || code=$?
  assert_eq 1 "$code"
  assert_eq '用法：merge-finish.sh commit "<消息>" [<branch>] [--approve-rerun "<证据和决定>"] | abort [<branch>]' "$usage"
fi

export TEST_MERGE_PYTHON_FLAG="$TEST_TMP/bytecode flag"
mkdir -p .claude/codex-lead
cat >.claude/codex-lead/config.env <<'CONFIG'
CL_INSTALL='printf "%s\n" "${PYTHONDONTWRITEBYTECODE:-unset}" >"$TEST_MERGE_PYTHON_FLAG"'
CONFIG
git add .claude/codex-lead/config.env
git commit -qm config
test_stage paths
worktree="$CODEX_LEAD_WT_ROOT/paths"
printf 'ready\n' >"$worktree/base.txt"
cl state set paths reviewed_commit "\"$(cl snapshot paths)\""
output="$(cl merge-verify codex/paths)"
assert_eq unset "$(cat "$TEST_MERGE_PYTHON_FLAG")"

if command -v cygpath >/dev/null 2>&1; then
  log="$TEST_RUNS/merge-codex-paths.log"
  printed="$(printf '%s\n' "$output" | sed -n 's/^验证日志：//p')"
  assert_eq "$(cygpath -am -- "$log")" "$printed"
  journal="$(find "$CODEX_LEAD_HOME/locks" -name transaction.json)"
  MSYS2_ARG_CONV_EXCL='*' cl_py -B - "$printed" "$(cygpath -am -- "$journal")" \
    "$(cygpath -am -- "$worktree")" "$log" "$worktree" <<'PY'
import json
from pathlib import Path
import sys

printed, journal, worktree, shell_log, shell_worktree = sys.argv[1:]
path = Path(journal)
record = json.loads(path.read_text(encoding="utf-8"))
assert record["log"] == printed and not record["log"].startswith("/"), record
assert record["worktree"] == worktree and not record["worktree"].startswith("/"), record
log = Path(printed).read_text(encoding="utf-8")
assert f"===== install 完整日志 {printed}.install =====" in log, log

# A journal produced by the earlier port still supports resuming a check.
record.update(log=shell_log, worktree=shell_worktree, active_step="install")
path.write_text(json.dumps(record, ensure_ascii=False), encoding="utf-8")
PY
  rm -- "$TEST_MERGE_PYTHON_FLAG"
  output="$(cl merge-verify --resume codex/paths)"
  assert_contains "$output" 'blocked=0 rerun_approval=none txn=1'
  assert_eq unset "$(cat "$TEST_MERGE_PYTHON_FLAG")"
fi

cl merge-finish abort codex/paths
