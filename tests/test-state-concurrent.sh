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
for index in 1 2 3; do
  cl state _edit state <<'PY' &
counter = state.get("counter", 0)
time.sleep(0.15)
state["counter"] = counter + 1
PY
  writers[$index]=$!
done
for index in 1 2 3; do
  wait "${writers[$index]}" || failed=1
done
[[ "$failed" = 0 ]]
assert_eq '3' "$(cl state get state counter)"
