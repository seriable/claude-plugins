#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T01 状态读写和旧布局\n'
test_repo

mkdir -p "$TEST_RUNS"
printf '旧任务\n' >"$TEST_RUNS/旧 stage.md"
printf '旧会话\n' >"$TEST_RUNS/旧 stage.session"
printf '引导阶段\n' >"$TEST_RUNS/demo-onboarding.md"
printf '返修执行日志\n' >"$TEST_RUNS/demo-onboarding-r2.log"
printf '后续执行总结\n' >"$TEST_RUNS/demo-onboarding-r2-last.txt"
for artifact in demo-onboarding-triage demo-onboarding-cr1 demo-onboarding-cr1-claude-1 \
  demo-onboarding-focus demo-onboarding-review demo-onboarding-addendum demo-onboarding-r2 \
  merge-codex-demo-onboarding; do
  printf '附属记录\n' >"$TEST_RUNS/$artifact.md"
  printf '附属日志\n' >"$TEST_RUNS/$artifact.log"
done
printf '审查提示\n' >"$TEST_RUNS/demo-onboarding.prompt.md"
printf '尚未启动的任务\n' >"$TEST_RUNS/before-launch.md"
printf '阶段名字以 review 结尾\n' >"$TEST_RUNS/settings-review.md"
printf '旧会话\n' >"$TEST_RUNS/settings-review.session"
printf '尚未启动且有后缀\n' >"$TEST_RUNS/checklist-focus.md"
printf '索引阶段的报告\n' >"$TEST_RUNS/新 stage-cr1.md"
printf '无任务说明的日志\n' >"$TEST_RUNS/standalone.log"
cl state set "新 stage" feature '"有 中文"'
cl state set "新 stage" owns '["目录 空格/**", "root.txt"]'
cl state set "新 stage" round 2
assert_eq '"有 中文"' "$(cl state get "新 stage" feature)"
assert_eq '["目录 空格/**", "root.txt"]' "$(cl state get "新 stage" owns)"
assert_eq '2' "$(cl state get "新 stage" round)"

# A crash after publishing an addendum but before renaming state.json must still block merge.
mkdir -p "$TEST_RUNS/新 stage/addenda"
printf '待补充\n' >"$TEST_RUNS/新 stage/addenda/01.md"
assert_eq '{"01": "pending"}' "$(cl state get "新 stage" addenda)"
assert_eq '"drafted"' "$(cl state get "新 stage" phase)"
assert_eq '""' "$(cl state get "新 stage" merged_commit)"

listing="$(cl state list)"
assert_eq $'before-launch\tlegacy\nchecklist-focus\tlegacy\ndemo-onboarding\tlegacy\nsettings-review\tlegacy\n新 stage\tdrafted\n旧 stage\tlegacy\nstages=6' "$listing"
if cl state set "新 stage" round invalid; then
  echo "无效 JSON 被写入" >&2
  exit 1
fi
assert_eq '2' "$(cl state get "新 stage" round)"
