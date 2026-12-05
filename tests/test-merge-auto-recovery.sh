#!/usr/bin/env bash
printf 'CL-T23 缺失原始自动合并树时拒绝续做和提交\n'
. "$(dirname "$0")/lib.sh"
test_repo

printf 'base.txt merge=keep-main\n' >.gitattributes
printf 'first\nmiddle\nlast\n' >base.txt
git add .gitattributes base.txt
git commit -qm 'configure merge driver'
git config merge.keep-main.driver true
test_stage recovery
printf 'base.txt merge\n' >"$CODEX_LEAD_WT_ROOT/recovery/.gitattributes"
printf 'first\nmiddle\nstage\n' >"$CODEX_LEAD_WT_ROOT/recovery/base.txt"
cl state set recovery reviewed_commit "\"$(cl snapshot recovery)\""
printf 'main\nmiddle\nlast\n' >base.txt
git add base.txt
git commit -qm 'change first line'
cl merge-verify codex/recovery
journal="$(find "$CODEX_LEAD_HOME/locks" -name transaction.json)"
base="$(git rev-parse HEAD)"
original_tree="$(git write-tree)"

set_auto_tree() {
  cl_py - "$(cl_native_path "$journal")" "$1" "$base" "$original_tree" <<'PY'
import json
from pathlib import Path
import sys

path, value, commit, tree = sys.argv[1:]
path = Path(path)
txn = json.loads(path.read_text(encoding="utf-8"))
txn.pop("observed_merge", None)
if value == "missing":
    txn.pop("auto_tree", None)
else:
    txn["auto_tree"] = {
        "empty": "", "null": None, "None": "None", "invalid": "not-an-oid",
        "unknown": "0" * len(commit), "commit": commit, "newline": tree + "\n",
    }[value]
path.write_text(json.dumps(txn), encoding="utf-8")
PY
}

assert_eq $'main\nmiddle\nlast' "$(cat base.txt)"
# With the merged attributes the ordinary text driver would combine both lines.
printf 'main\nmiddle\nstage\n' >base.txt
git add base.txt
for tree in missing empty null None invalid unknown commit newline; do
  set_auto_tree "$tree"
  code=0
  output="$(cl merge-verify --resume codex/recovery 2>&1)" || code=$?
  [[ "$code" != 0 ]]
  assert_contains "$output" 'blocked=1 rerun_approval=none txn=1'
  assert_contains "$output" '缺少原始自动合并树'
  assert_contains "$output" 'merge-finish.sh abort codex/recovery'
  assert_eq "$base" "$(git rev-parse HEAD)"
  code=0
  output="$(cl merge-finish commit 'must fail' codex/recovery 2>&1)" || code=$?
  [[ "$code" != 0 ]]
  assert_contains "$output" '缺少原始自动合并树'
  assert_contains "$output" 'merge-finish.sh abort codex/recovery'
  assert_eq "$base" "$(git rev-parse HEAD)"
done
cl merge-finish abort codex/recovery
