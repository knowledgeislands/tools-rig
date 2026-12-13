#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/helpers/isolate.bash"
  rig_test_isolate
  RIG=$BATS_TEST_DIRNAME/../bin/rig
  CONFIG_HOME=$BATS_TEST_TMPDIR/config
  TEST_HOME=$BATS_TEST_TMPDIR/home
  UV_FAKE=$BATS_TEST_TMPDIR/uv
  UV_LOG=$BATS_TEST_TMPDIR/uv.log
  mkdir -p "$CONFIG_HOME/conf.d" "$TEST_HOME"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "CALL" >>"$UV_LOG"' \
    'for argument in "$@"; do printf " <%s>" "$argument" >>"$UV_LOG"; done' \
    'printf "\n" >>"$UV_LOG"' \
    'if [ "$1 $2" = "tool list" ]; then printf "%s\n" "headroom-ai v1.0.0"; fi' >"$UV_FAKE"
  chmod +x "$UV_FAKE"
  printf '%s\n' \
    '[rig]' 'schema = 1' 'default-profile = "default"' \
    '[category.core]' 'name = "Core"' 'purpose = "Core tools"' \
    '[tool.headroom]' 'name = "Headroom"' 'category = "core"' 'purpose = "Manage context"' \
    'rationale = "Exercise uv extras"' 'platforms = ["macos"]' \
    'install.provider = "uv"' 'install.kind = "tool"' 'install.locator = "headroom-ai[all]"' \
    '[profile.default]' 'tools = ["headroom"]' \
    '[provider.uv]' "executable = \"$UV_FAKE\"" >"$CONFIG_HOME/rig.toml"
}

output_has_table_row() {
  local expected

  expected=$1
  printf '%s\n' "$output" | awk -v expected="$expected" '
    { gsub(/  +/, "\t"); if ($0 == expected) found = 1 }
    END { exit !found }
  '
}

@test "uv extras locator observes base distribution as present" {
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    UV_LOG="$UV_LOG" "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'headroom\tuv\tpresent\t-'
  grep -F 'CALL <tool> <list>' "$UV_LOG"
}

@test "uv apply preserves authored extras locator" {
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    UV_LOG="$UV_LOG" "$RIG" apply
  [ "$status" -eq 0 ]
  grep -Fx 'CALL <tool> <install> <--python-preference> <only-managed> <headroom-ai[all]>' "$UV_LOG"
}

broken_uv_environment() {
  local tools=$BATS_TEST_TMPDIR/uv-tools

  mkdir -p "$tools/headroom-ai/bin"
  ln -s "$BATS_TEST_TMPDIR/gone/python3" "$tools/headroom-ai/bin/python"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    "if [ \"\$*\" = 'tool dir' ]; then printf '%s\\n' '$tools'; exit 0; fi" \
    'printf "CALL" >>"$UV_LOG"' \
    'for argument in "$@"; do printf " <%s>" "$argument" >>"$UV_LOG"; done' \
    'printf "\n" >>"$UV_LOG"' >"$UV_FAKE"
}

@test "uv tool whose interpreter has gone is a drifted doctor finding naming the reinstall" {
  broken_uv_environment

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    UV_LOG="$UV_LOG" "$RIG" doctor
  [[ "$output" == *'headroom: drifted via uv (interpreter-missing); owner=uv; action=reinstall-with-rig-apply'* ]] || { printf '%s\n' "$output" >&3; false; }
  [[ "$output" != *'headroom: missing'* ]] || false
}

@test "apply reinstalls a uv tool whose interpreter has gone" {
  broken_uv_environment

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    UV_LOG="$UV_LOG" "$RIG" apply
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fx 'CALL <tool> <install> <--reinstall> <--python-preference> <only-managed> <headroom-ai[all]>' "$UV_LOG"
}

@test "a declaration pins a uv Python and keeps the managed default" {
  sed -i.bak 's|^install.locator = "headroom-ai\[all\]"|&\ninstall.arguments = ["--python", "3.14"]|' "$CONFIG_HOME/rig.toml"
  grep -F 'install.arguments' "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    UV_LOG="$UV_LOG" "$RIG" apply
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fx 'CALL <tool> <install> <--python> <3.14> <--python-preference> <only-managed> <headroom-ai[all]>' "$UV_LOG"
}

@test "a declaration opts out of the managed uv Python with its own preference" {
  sed -i.bak 's|^install.locator = "headroom-ai\[all\]"|&\ninstall.arguments = ["--python-preference", "system"]|' "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    UV_LOG="$UV_LOG" "$RIG" apply
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fx 'CALL <tool> <install> <--python-preference> <system> <headroom-ai[all]>' "$UV_LOG"
}
