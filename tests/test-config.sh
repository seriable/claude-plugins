#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
printf 'CL-T07 初始化与含中文、空格和引号的本机配置\n'
test_repo

unset CODEX_LEAD_WT_ROOT
configured="$TEST_TMP/工作树 '引号 root"
configured="$(cl_native_path "$configured")"
cl setup --init --wt-root "$configured"
config="$TEST_REPO/.claude/codex-lead/config.env"
local_config="$TEST_REPO/.claude/codex-lead/local.env"
grep -Fx "CL_RERUN=''" "$config"
. "$local_config"
assert_eq "$configured" "$CODEX_LEAD_WT_ROOT"
. "$TEST_SCRIPTS/env.sh"
assert_eq "$(cl_shell_path "$configured")/_runs" "$CL_RUNS"
assert_eq "$CODEX_LEAD_HOME/locks" "$CL_LOCKS"
assert_eq "" "$CL_RERUN"

printf "CL_RERUN='printf rerun'\n" >>"$config"
cl setup --init
. "$TEST_SCRIPTS/env.sh"
assert_eq "printf rerun" "$CL_RERUN"

cfg="$CODEX_HOME/config.toml"
assert_contains "$(cl setup --check)" 'sandbox_mode：（未设置）'
[[ ! -e "$cfg" ]]
cl setup --apply
assert_eq $'[features]\nmulti_agent_v2 = true' "$(cat "$cfg")"

cat >"$TEST_TMP/before.toml" <<'TOML'
sandbox_mode = "workspace-write" # keep this setting
[features] # root features
multi_agent_v2 = false # preserve this comment

[profiles.other.features]
multi_agent_v2 = false
TOML
cp "$TEST_TMP/before.toml" "$cfg"
assert_contains "$(cl setup --check)" 'sandbox_mode："workspace-write"'
cmp "$TEST_TMP/before.toml" "$cfg"
assert_contains "$(cl setup --apply)" 'Codex 子代理已启用'
sed 's/multi_agent_v2 = false #/multi_agent_v2 = true #/' "$TEST_TMP/before.toml" >"$TEST_TMP/expected.toml"
cmp "$TEST_TMP/expected.toml" "$cfg"

cat >"$TEST_TMP/dotted.toml" <<'TOML'
features . "multi_agent_v2" = false # keep the dotted key
"sandbox_mode" = "danger-full-access"
TOML
cp "$TEST_TMP/dotted.toml" "$cfg"
for option in --check --apply; do
  output="$(cl setup "$option")"
  assert_contains "$output" 'sandbox_mode："danger-full-access"'
  assert_contains "$output" '早期版本的本插件曾写入此项'
  assert_contains "$output" 'config.toml.bak-*'
  if [[ "$option" = --check ]]; then cmp "$TEST_TMP/dotted.toml" "$cfg"; fi
done
sed 's/ = false #/ = true #/' "$TEST_TMP/dotted.toml" >"$TEST_TMP/dotted-expected.toml"
cmp "$TEST_TMP/dotted-expected.toml" "$cfg"
cp "$TEST_TMP/dotted.toml" "$TEST_TMP/fallback.toml"
without_tomllib() {
  cl_py -c '
import runpy, sys
sys.modules["tomllib"] = None
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
' "$(cl_native_path "$TEST_SCRIPTS/setup-config.py")" "$(cl_native_path "$TEST_TMP/fallback.toml")" "$1"
}
output="$(without_tomllib 1)"
assert_contains "$output" 'MISS:'
assert_contains "$output" 'features.multi_agent_v2 = true'
cmp "$TEST_TMP/dotted.toml" "$TEST_TMP/fallback.toml"
cat >"$TEST_TMP/fallback-check.toml" <<'TOML'
notify = ["test", "done"]
"sandbox_mode" = "danger-full-access"
[profiles.other]
sandbox_mode = "workspace-write"
TOML
cp "$TEST_TMP/fallback-check.toml" "$TEST_TMP/fallback.toml"
output="$(without_tomllib 0)"
assert_contains "$output" 'sandbox_mode："danger-full-access"'
assert_contains "$output" 'config.toml.bak-*'
cmp "$TEST_TMP/fallback-check.toml" "$TEST_TMP/fallback.toml"

for text in 'features = { multi_agent_v2 = false }' $'features.multi_agent_v2 = false\n[features]'; do
  printf '%s\n' "$text" >"$TEST_TMP/refused.toml"
  cp "$TEST_TMP/refused.toml" "$cfg"
  code=0
  output="$(cl setup --apply 2>&1)" || code=$?
  assert_eq 1 "$code"
  assert_contains "$output" 'features.multi_agent_v2 = true'
  cmp "$TEST_TMP/refused.toml" "$cfg"
done

user_config="$CODEX_LEAD_HOME/settings.env"
cl config set reviewers 2
cl config set reviewers 4 --project
cp "$user_config" "$TEST_TMP/user-settings"
cp "$config" "$TEST_TMP/project-settings"
for arguments in before after user; do
  case "$arguments" in
    before) set -- 4 --project ;;
    after) set -- --project extra ;;
    user) set -- extra ;;
  esac
  if cl config unset reviewers "$@"; then
    echo "unset 接受了多余参数" >&2
    exit 1
  fi
  cmp "$TEST_TMP/user-settings" "$user_config"
  cmp "$TEST_TMP/project-settings" "$config"
done
cl config unset reviewers --project
cmp "$TEST_TMP/user-settings" "$user_config"
if grep -q '^CL_REVIEWERS=' "$config"; then exit 1; fi
cl config unset reviewers
if grep -q '^CL_REVIEWERS=' "$user_config"; then exit 1; fi

# review_rounds：默认 2，只接受 1–9，项目层覆盖用户层
output="$(cl config)"
assert_contains "$output" 'review_rounds = 2'
for bad in 0 10 x ''; do
  if cl config set review_rounds "$bad" 2>/dev/null; then echo "review_rounds 接受了 $bad" >&2; exit 1; fi
done
cl config set review_rounds 3
cl config set review_rounds 1 --project
output="$(cl config)"
assert_contains "$output" 'review_rounds = 1'
grep -q "^CL_REVIEW_ROUNDS='3'" "$user_config"
cl config unset review_rounds --project
assert_contains "$(cl config)" 'review_rounds = 3'
cl config unset review_rounds
assert_contains "$(cl config)" 'review_rounds = 2'

# 环境变量覆盖与本机配置来源
cl config set review_rounds 3 --project
printf "CL_REVIEW_ROUNDS='5'\n" >>"$(dirname "$config")/local.env"
output="$(cl config)"
assert_contains "$output" 'review_rounds = 5'
assert_contains "$output" '本机'
output="$(CODEX_LEAD_REVIEW_ROUNDS=1 cl config)"
assert_contains "$output" 'review_rounds = 1'
assert_contains "$output" '环境变量 CODEX_LEAD_REVIEW_ROUNDS'
grep -v '^CL_REVIEW_ROUNDS=' "$(dirname "$config")/local.env" >"$TEST_TMP/local.env" || true
mv "$TEST_TMP/local.env" "$(dirname "$config")/local.env"
assert_contains "$(cl config)" 'review_rounds = 3'
cl config unset review_rounds --project

# enabled：默认关闭，按项目开启；init 生成的配置默认开启
unset CODEX_LEAD_ENABLED
assert_eq on "$(cl config get enabled)"
grep -q "^CL_ENABLED='on'" "$config"
cl config set enabled off --project
assert_eq off "$(cl config get enabled)"
assert_contains "$(cl config)" 'enabled      = off'
cl config unset enabled --project
assert_eq off "$(cl config get enabled)"
code=0
output="$(cl new-worktree codex/closed closed 2>&1)" || code=$?
assert_eq 78 "$code"
assert_contains "$output" '/codex-lead:on'
[[ ! -e "$CODEX_LEAD_WT_ROOT/closed" ]]
assert_eq on "$(CODEX_LEAD_ENABLED=on cl config get enabled)"
if cl config set enabled yes 2>/dev/null; then echo "enabled 接受了 yes" >&2; exit 1; fi
cl config set enabled on --project
assert_eq on "$(cl config get enabled)"
if cl config get nothing 2>/dev/null; then echo "get 接受了未知设置" >&2; exit 1; fi
cl new-worktree codex/opened opened >/dev/null
[[ -d "$CODEX_LEAD_WT_ROOT/opened" ]]
