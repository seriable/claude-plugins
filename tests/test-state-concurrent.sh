#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T02 并发阶段写入\n'
test_repo

writers=()
for index in 1 2 3 4 5 6; do
  cl state set state "writer_$index" "$index" &
  writers+=("$!")
done
failed=0
for writer in "${writers[@]}"; do
  wait "$writer" || failed=1
done
[[ "$failed" = 0 ]]
value="$(cl state get state)"
for index in 1 2 3 4 5 6; do
  assert_eq "$index" "$(cl_json_get "writer_$index" <<<"$value")"
done

# Guarantee that the locked operation reads and updates as one transaction.
mkdir -p "$TEST_TMP/ops"
cat >"$TEST_TMP/ops/counter.py" <<'PY'
counter = state.get("counter", 0)
time.sleep(0.15)
state["counter"] = counter + 1
PY
export CODEX_LEAD_OPS_DIR="$(cl_native_path "$TEST_TMP/ops")"
for index in 1 2 3; do
  cl state _op counter state &
  writers[$index]=$!
done
for index in 1 2 3; do
  wait "${writers[$index]}" || failed=1
done
[[ "$failed" = 0 ]]
assert_eq '3' "$(cl state get state counter)"

# 只执行事务目录里有名字的文件。
for bad in missing ../counter 'counter;x'; do
  if cl state _op "$bad" state 2>/dev/null; then echo "接受了无效事务 $bad" >&2; exit 1; fi
done
assert_eq '3' "$(cl state get state counter)"
