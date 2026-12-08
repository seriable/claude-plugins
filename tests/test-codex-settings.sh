#!/usr/bin/env bash
printf 'CL-T28 Codex 额外参数、token 统计和运行超时\n'
. "$(dirname "$0")/lib.sh"
test_repo

export TEST_FAKE_CODEX_ARGS="$TEST_TMP/codex-args"
mkdir -p .claude/codex-lead
cat >.claude/codex-lead/config.env <<'CONFIG'
CL_CODEX_ARGS='-m writer-model -c model_reasoning_effort=high'
CL_CODEX_REVIEW_ARGS='-m review-model'
CONFIG
git add .claude/codex-lead/config.env
git commit -qm config
test_stage settings
brief="$TEST_TMP/brief.md"
printf '# 任务\n' >"$brief"
cl brief settings "$brief"

# 写代码的运行带上 codex_args，摘要和索引里有 token 数。
export TEST_FAKE_CODEX_BODY='printf "edit\n" >>base.txt; printf "tokens used\n1,234\n"'
output="$(cl run-codex settings settings)"
assert_contains "$output" 'tokens=1234'
assert_contains "$(cat "$TEST_FAKE_CODEX_ARGS")" \
  'exec --dangerously-bypass-approvals-and-sandbox -m writer-model -c model_reasoning_effort=high -C'
assert_contains "$(cl state get settings runs)" '"tokens": 1234'

# 审查的运行带上 codex_review_args。
export TEST_FAKE_CODEX_BODY='printf "tokens used\n88\n"'
export TEST_FAKE_CODEX_REPORT=$'### Findings\nNone.'
output="$(cl codex-review settings-cr1 settings)"
assert_contains "$output" 'report=1 tokens=88'
assert_contains "$(cat "$TEST_FAKE_CODEX_ARGS")" 'exec --dangerously-bypass-approvals-and-sandbox -m review-model --output-schema '
assert_contains "$(cl state get settings reviews)" '"tokens": 88'

# 续接同样带参数；设了超时后经由看护锁运行，退出码 124 记为 timeout 停工。
cl config set codex_timeout 5 --project
export TEST_FAKE_CODEX_BODY='printf "more\n" >>base.txt' TEST_FAKE_CODEX_EXIT=124
code=0
output="$(cl run-codex settings-r1 settings --resume 'abcdef01-2345-6789-abcd-ef0123456789')" || code=$?
assert_eq 124 "$code"
assert_contains "$output" 'reason=timeout'
assert_contains "$(cat "$TEST_FAKE_CODEX_ARGS")" \
  'exec resume abcdef01-2345-6789-abcd-ef0123456789 --dangerously-bypass-approvals-and-sandbox -m writer-model'
assert_eq '"stalled"' "$(cl state get settings phase)"
assert_contains "$(cl lock status)" 'locks=0'

# 看护锁到时间就结束整棵进程树，包括脱离了包装进程的后代。
marker="$TEST_TMP/survivor"
code=0
start=$SECONDS
output="$(cl lock run watchdog --timeout 2 -- bash -c "(sleep 60; touch '$marker') & sleep 60" 2>&1)" || code=$?
assert_eq 124 "$code"
assert_contains "$output" 'lock=watchdog acquired=1 exit=124'
[[ "$((SECONDS - start))" -lt 45 ]]
assert_contains "$(cl lock status)" 'locks=0'
[[ ! -e "$marker" ]]

# 用量汇总：写代码和审查分开。
output="$(cl usage)"
assert_contains "$output" $'settings\tstalled\t2\t1234\t1\t88'
assert_contains "$output" 'stages=1 coding_tokens=1234 review_tokens=88 total_tokens=1322'
assert_contains "$(cl usage nothing)" 'stages=0'

# 结构化审查：JSON 草稿保存下来并渲染成固定格式的 Markdown；triage 表格行由脚本生成。
export TEST_FAKE_CODEX_EXIT=0 TEST_FAKE_CODEX_BODY=:
export TEST_FAKE_CODEX_REPORT='{"findings":[{"severity":"minor","trigger":"reachable","title":"次要 问题","location":"a.sh:3","problem":"p2","scenario":"s2","fix":"f2"},{"severity":"major","trigger":"observed","title":"重试|丢失","location":"base.txt:1","problem":"p1","scenario":"s1","fix":"f1"}],"known_limitations":[{"case":"构造的输入","location":"b.sh:9"}],"disputes":[],"checked":"读了 diff"}'
output="$(cl codex-review settings-cr2 settings)"
assert_contains "$output" 'findings=2'
assert_contains "$output" 'format=json'
report="$TEST_RUNS/settings/reviews/cr2-codex"
assert_contains "$(head -n 2 "$report.md")" '- **[severity: major] [trigger: observed] 重试|丢失** — `base.txt:1`'
assert_contains "$(cat "$report.md")" '- 构造的输入 — b.sh:9'
[[ -f "$report.json" ]]
assert_contains "$(cat "$TEST_FAKE_CODEX_CAPTURE")" 'JSON object required by the output schema'
rows="$(cl triage-rows settings cr2)"
assert_contains "$rows" '| cr2-codex-2 | codex | major | observed | 重试\|丢失（base.txt:1） |  |  |'
assert_contains "$rows" '| cr2-codex-3 | codex | — | constructed | 构造的输入（b.sh:9） | 已知限制 |  |'

# 关掉结构化输出：不带 schema，提示里也没有 JSON 要求。
cl config set review_format markdown --project
export TEST_FAKE_CODEX_REPORT=$'### Findings\n- **[severity: minor] [trigger: reachable] x** — `a:1`'
output="$(cl codex-review settings-cr3 settings)"
assert_contains "$output" 'findings=1'
assert_contains "$output" 'format=markdown'
if grep -q 'output-schema' "$TEST_FAKE_CODEX_ARGS" || grep -q 'JSON object' "$TEST_FAKE_CODEX_CAPTURE"; then
  echo "markdown 格式仍然带了结构化输出" >&2
  exit 1
fi
[[ ! -e "$TEST_RUNS/settings/reviews/cr3-codex.json" ]]
