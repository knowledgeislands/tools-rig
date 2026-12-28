#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/helpers/isolate.bash"
  rig_test_isolate
  RIG=${RIG_TEST_EXECUTABLE:-$BATS_TEST_DIRNAME/../bin/rig}
  CONFIG_HOME=$BATS_TEST_TMPDIR/config-$BATS_TEST_NUMBER
  TEST_HOME=$BATS_TEST_TMPDIR/home-$BATS_TEST_NUMBER
  FAKE_BIN=$BATS_TEST_TMPDIR/bin-$BATS_TEST_NUMBER
  CALL_LOG=$BATS_TEST_TMPDIR/calls-$BATS_TEST_NUMBER
  STATE_HOME=$BATS_TEST_TMPDIR/state-$BATS_TEST_NUMBER
  mkdir -p "$CONFIG_HOME" "$TEST_HOME" "$FAKE_BIN"
  write_fake_provider brew
  write_fake_provider uv
  write_fake_provider mise
  write_fake_provider npm
  write_fake_provider chezmoi
  write_lifecycle_config
}

write_fake_provider() {
  local provider=$1
  cat >"$FAKE_BIN/$provider" <<'SCRIPT'
#!/usr/bin/env bash
case "${0##*/}:$1" in
  brew:outdated)
    case "$*" in
      *--formula*) printf 'brew-one\n' ;;
      *--cask*) printf 'brew-two\n' ;;
    esac
    exit 0 ;;
  brew:info) printf '[{"artifacts":[{"app":["Absent Fixture.app"]}]}]\n'; exit 0 ;;
  mas:outdated) printf '497799835  Store App  (1.0 -> 2.0)\n'; exit 0 ;;
esac
printf '%s\t' "${0##*/}" >>"$RIG_TEST_LOG"
printf '%s\n' "$*" >>"$RIG_TEST_LOG"
# Each read reports the tool missing until a native mutation has installed or
# upgraded it, so an upgrade changes what the next read sees.
case "${0##*/}:$*" in
  'uv:tool list')
    if grep -q "^uv"$'\t'"tool upgrade ruff$" "$RIG_TEST_LOG"; then printf 'ruff v2.0.0\n- ruff\n'; fi
    exit 0 ;;
  mise:which*)
    grep -q "^mise"$'\t'"upgrade node$" "$RIG_TEST_LOG" || exit 1
    printf '/fixture/mise/installs/node/2.0.0/bin/node\n' ;;
  npm:list*)
    grep -q "^npm"$'\t'"install --global typescript$" "$RIG_TEST_LOG" || exit 1
    printf '/fixture/lib\n`-- typescript@2.0.0\n' ;;
esac
SCRIPT
  chmod +x "$FAKE_BIN/$provider"
}

write_lifecycle_config() {
  cat >"$CONFIG_HOME/rig.toml" <<EOF
[rig]
schema = 1
default-profile = "default"

[category.core]
name = "Core"
purpose = "Exercise provider lifecycle"

[tool.brew-one]
name = "Brew One"
category = "core"
purpose = "Exercise Homebrew lifecycle"
rationale = "The fixture needs a first Homebrew tool"
platforms = ["any"]
install.provider = "homebrew"
install.kind = "formula"
install.locator = "brew-one"
install.platforms = ["any"]

[tool.brew-two]
name = "Brew Two"
category = "core"
purpose = "Exercise declaration-scoped cask upgrades"
rationale = "The fixture needs a second Homebrew tool"
platforms = ["any"]
install.provider = "homebrew"
install.kind = "cask"
install.locator = "brew-two"
install.platforms = ["any"]

[tool.ruff]
name = "Ruff"
category = "core"
purpose = "Exercise uv lifecycle"
rationale = "The fixture covers extras-normalised updates"
platforms = ["any"]
install.provider = "uv"
install.kind = "tool"
install.locator = "ruff[format]"
install.platforms = ["any"]

[tool.node]
name = "Node"
category = "core"
purpose = "Exercise mise lifecycle"
rationale = "The fixture covers native runtime management"
platforms = ["any"]
install.provider = "mise"
install.kind = "tool"
install.locator = "node"
install.platforms = ["any"]

[tool.typescript]
name = "TypeScript"
category = "core"
purpose = "Exercise npm lifecycle"
rationale = "The fixture covers global package management"
platforms = ["any"]
install.provider = "npm"
install.kind = "global"
install.locator = "typescript"
install.platforms = ["any"]
requires = ["node"]

[tool.dotfiles]
name = "Dotfiles"
category = "core"
purpose = "Exercise unsupported lifecycle reporting"
rationale = "Chezmoi convergence must not imply upgrade support"
platforms = ["any"]
install.provider = "chezmoi"
install.kind = "target"
install.locator = ".zshrc"
install.platforms = ["any"]

[profile.default]
tools = ["brew-one", "brew-two", "ruff", "node", "typescript", "dotfiles"]
EOF
}

run_rig() {
  env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$STATE_HOME" \
    RIG_PLATFORM=fixture RIG_TEST_LOG="$CALL_LOG" PATH="$FAKE_BIN:$PATH" "$RIG" "$@"
}

write_mixed_homebrew_fixture() {
  unset NONINTERACTIVE
  cat >"$CONFIG_HOME/rig.toml" <<'EOF'
[rig]
schema = 1
default-profile = "default"

[category.core]
name = "Core"
purpose = "Exercise independent Homebrew upgrade results"

[tool.cask-failure]
name = "Cask Failure"
category = "core"
purpose = "Exercise a native cask failure"
rationale = "The failure must remain distinct from known interactivity"
platforms = ["any"]
install.provider = "homebrew"
install.kind = "cask"
install.locator = "failing-cask"

[tool.formula-success]
name = "Formula Success"
category = "core"
purpose = "Exercise an independent formula after the failed cask"
rationale = "One native failure must not mask the next declaration"
platforms = ["any"]
install.provider = "homebrew"
install.kind = "formula"
install.locator = "ready-formula"

[tool.store-app]
name = "Store App"
category = "core"
purpose = "Exercise the conservative App Store exclusion"
rationale = "Unattended runs leave App Store interaction to a person"
platforms = ["any"]
install.provider = "mas"
install.kind = "app"
install.locator = "497799835"

[profile.default]
tools = ["store-app", "formula-success", "cask-failure"]
EOF
  cat >"$FAKE_BIN/brew" <<'SCRIPT'
#!/usr/bin/env bash
# Read-only queries are answered without being logged: the call log records mutations.
case "$*" in
  'outdated --formula --verbose') printf 'ready-formula\n'; exit 0 ;;
  'outdated --cask --greedy-auto-updates --verbose') printf 'failing-cask\n'; exit 0 ;;
  'info --cask --json=v2 failing-cask') printf '[{"artifacts":[{"app":["Absent Fixture.app"]}]}]\n'; exit 0 ;;
esac
printf 'brew\t%s\n' "$*" >>"$RIG_TEST_LOG"
printf 'brew-noninteractive\t%s\n' "${NONINTERACTIVE:-unset}" >>"$RIG_TEST_LOG"
if IFS= read -r answer; then
  printf 'brew-stdin\t%s\n' "$answer" >>"$RIG_TEST_LOG"
else
  printf 'brew-stdin\tend-of-file\n' >>"$RIG_TEST_LOG"
fi
case "$*" in
  'upgrade --cask failing-cask') exit 7 ;;
  'upgrade --formula ready-formula') exit 0 ;;
  *) exit 99 ;;
esac
SCRIPT
  cat >"$FAKE_BIN/mas" <<'SCRIPT'
#!/usr/bin/env bash
if [ "$1" = outdated ]; then
  printf '497799835  Store App  (1.0 -> 2.0)\n'
  exit 0
fi
printf 'mas\t%s\n' "$*" >>"$RIG_TEST_LOG"
case "$*" in
  'upgrade 497799835') exit 0 ;;
  *) exit 99 ;;
esac
SCRIPT
  chmod +x "$FAKE_BIN/brew" "$FAKE_BIN/mas"
}

@test "mise and npm are implicit built-in installation providers" {
  run run_rig apply --dry-run

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'node\tmise\tplanned\t-' || false
  rig_test_report_contains "$output" $'typescript\tnpm\tplanned\t-' || false

  run run_rig apply

  [ "$status" -eq 0 ]
  grep -Fqx $'mise\tinstall node' "$CALL_LOG"
  grep -Fqx $'npm\tinstall --global typescript' "$CALL_LOG"
}

@test "upgrade dry-run plans each declared installation and reports unsupported providers" {
  run run_rig upgrade --dry-run

  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'brew-one\thomebrew\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'brew-two\thomebrew\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'ruff\tuv\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'node\tmise\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'typescript\tnpm\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'dotfiles\tchezmoi\tskipped\tunsupported-upgrade' || false
  [ ! -e "$CALL_LOG" ]
}

@test "upgrade invokes only fixed built-in lifecycle operations" {
  run run_rig upgrade

  [ "$status" -eq 0 ]
  grep -Fqx $'brew\tupgrade --formula brew-one' "$CALL_LOG"
  grep -Fqx $'brew\tupgrade --cask brew-two' "$CALL_LOG"
  grep -Fqx $'uv\ttool upgrade ruff' "$CALL_LOG"
  grep -Fqx $'mise\tupgrade node' "$CALL_LOG"
  grep -Fqx $'npm\tinstall --global typescript' "$CALL_LOG"
  [ "$(grep -Fc $'brew\tupgrade' "$CALL_LOG")" -eq 2 ]
  ! grep -Eq 'bundle|cleanup' "$CALL_LOG" || false
}

@test "upgrade reports an unavailable lifecycle executable and still advances the rest" {
  printf '%s\n' '' '[provider.uv]' "executable = \"$FAKE_BIN/absent-uv\"" >>"$CONFIG_HOME/rig.toml"

  run run_rig upgrade --dry-run

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'ruff\tuv\tunavailable\texecutable-unavailable' || false
  rig_test_report_contains "$output" $'brew-one\thomebrew\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'brew-two\thomebrew\tplanned\tupgrade' || false
  [[ "$output" == *'Summary: planned=4 completed=0 failed=0 unavailable=1 skipped=1 waiting=0'* ]] || false
  [ ! -e "$CALL_LOG" ]

  run run_rig upgrade

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'ruff\tuv\tunavailable\texecutable-unavailable' || false
  [[ "$output" == *'Summary: planned=0 completed=4 failed=0 unavailable=1 skipped=1 waiting=0'* ]] || false
  grep -Fqx $'brew\tupgrade --formula brew-one' "$CALL_LOG"
  grep -Fqx $'brew\tupgrade --cask brew-two' "$CALL_LOG"
  grep -Fqx $'mise\tupgrade node' "$CALL_LOG"
  grep -Fqx $'npm\tinstall --global typescript' "$CALL_LOG"
  [ "$(grep -Fc uv "$CALL_LOG")" -eq 0 ]
}

@test "an unattended upgrade gives native stdin EOF and retains the resulting failure" {
  cat >"$FAKE_BIN/uv" <<'SCRIPT'
#!/usr/bin/env bash
printf 'uv\t%s\n' "$*" >>"$RIG_TEST_LOG"
if [ "$1" = tool ] && [ "$2" = upgrade ]; then
  if IFS= read -r answer; then
    printf 'uv-stdin\t%s\n' "$answer" >>"$RIG_TEST_LOG"
  else
    printf 'uv-stdin\tend-of-file\n' >>"$RIG_TEST_LOG"
    exit 3
  fi
fi
SCRIPT
  chmod +x "$FAKE_BIN/uv"
  cat >"$FAKE_BIN/brew" <<'SCRIPT'
#!/usr/bin/env bash
case "$*" in
  'outdated --formula --verbose') printf 'brew-one\n'; exit 0 ;;
  'outdated --cask --greedy-auto-updates --verbose') printf 'brew-two\n'; exit 0 ;;
  info*) printf '[{"artifacts":[{"app":["Absent Fixture.app"]}]}]\n'; exit 0 ;;
esac
printf 'brew\t%s\n' "$*" >>"$RIG_TEST_LOG"
printf 'brew-noninteractive\t%s\n' "${NONINTERACTIVE:-unset}" >>"$RIG_TEST_LOG"
SCRIPT
  chmod +x "$FAKE_BIN/brew"

  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fqx $'uv-stdin\tend-of-file' "$CALL_LOG"
  grep -Fqx $'brew-noninteractive\t1' "$CALL_LOG"
  rig_test_report_contains "$output" $'ruff\tuv\tfailed\texit:3' || false
  rig_test_report_contains "$output" $'node\tmise\tcompleted\tupgrade' || false
}

@test "an unattended run records its outcome where a wrapper can read it" {
  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  report=$STATE_HOME/last-upgrade
  [ -f "$report" ] || false
  grep -Fqx $'rig-last-run\t1' "$report"
  grep -Fqx $'action\tupgrade' "$report"
  grep -Fqx $'profile\tdefault' "$report"
  grep -Fqx $'platform\tfixture' "$report"
  grep -Fqx $'status\t0' "$report"
  grep -Fqx $'result\tsucceeded' "$report"
  grep -Fqx $'summary\tplanned=0 completed=5 failed=0 unavailable=0 skipped=1 waiting=0' "$report"
  grep -Fqx $'TARGET\tPROVIDER\tRESULT\tDETAIL' "$report"
  grep -Fqx $'ruff\tuv\tcompleted\tupgrade' "$report"
  grep -Fqx $'dotfiles\tchezmoi\tskipped\tunsupported-upgrade' "$report"
  grep -Eq $'^finished\t[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$' "$report"
  [ "$(grep -Fc $'rig-last-run' "$report")" -eq 1 ]
  ! grep -Eq 'bundle|cleanup|manifest' "$report" || false
}

@test "an unattended dry run records nothing and an unsafe report target is left alone" {
  run run_rig upgrade --unattended --dry-run </dev/null

  [ "$status" -eq 0 ]
  [ ! -e "$STATE_HOME/last-upgrade" ] || false

  mkdir -p "$STATE_HOME/last-upgrade"

  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 0 ]
  [ -d "$STATE_HOME/last-upgrade" ] || false
  [[ "$output" == *'last-run report target is not a regular file'* ]] || false
}

@test "an unattended upgrade reports work needing a person as unavailable" {
  cat >"$CONFIG_HOME/rig.toml" <<EOF
[rig]
schema = 1
default-profile = "default"

[category.core]
name = "Core"
purpose = "Exercise provider lifecycle"

[tool.store-app]
name = "Store App"
category = "core"
purpose = "Exercise a Mac App Store lifecycle"
rationale = "An App Store upgrade needs a person signed in"
platforms = ["any"]
install.provider = "mas"
install.kind = "app"
install.locator = "497799835"
install.platforms = ["any"]

[tool.ruff]
name = "Ruff"
category = "core"
purpose = "Exercise uv lifecycle"
rationale = "The fixture proves independent work still advances"
platforms = ["any"]
install.provider = "uv"
install.kind = "tool"
install.locator = "ruff"
install.platforms = ["any"]

[profile.default]
tools = ["store-app", "ruff"]
EOF

  write_fake_provider mas

  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'store-app\tmas\tunavailable\tinteractive-required' || false
  rig_test_report_contains "$output" $'ruff\tuv\tcompleted\tupgrade' || false
  [ "$(grep -Fc mas "$CALL_LOG")" -eq 0 ]
  grep -Fqx $'store-app\tmas\tunavailable\tinteractive-required' \
    "$STATE_HOME/last-upgrade"

  run run_rig upgrade </dev/null

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'store-app\tmas\tcompleted\tupgrade' || false
  grep -Fqx $'mas\tupgrade 497799835' "$CALL_LOG"
}

@test "mixed unattended Homebrew outcomes remain independent and persist every row" {
  write_mixed_homebrew_fixture

  run run_rig upgrade --unattended <<< 'caller input must not reach native upgrades'

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'cask-failure\thomebrew\tfailed\texit:7' || false
  rig_test_report_contains "$output" $'formula-success\thomebrew\tcompleted\tupgrade' || false
  rig_test_report_contains "$output" $'store-app\tmas\tunavailable\tinteractive-required' || false
  [[ "$output" == *'Summary: planned=0 completed=1 failed=1 unavailable=1 skipped=0 waiting=0'* ]] || false
  [ "$(grep -c $'^brew\tupgrade' "$CALL_LOG")" -eq 2 ] || false
  [ "$(grep -Fc $'brew-stdin\tend-of-file' "$CALL_LOG")" -eq 2 ] || false
  [ "$(grep -Fc $'brew-noninteractive\t1' "$CALL_LOG")" -eq 2 ] || false
  [ "$(grep $'^brew\tupgrade' "$CALL_LOG")" = $'brew\tupgrade --cask failing-cask\nbrew\tupgrade --formula ready-formula' ] || false
  ! grep -Eq 'bundle|cleanup|^mas' "$CALL_LOG" || false
  ! grep -Fq 'caller input' "$CALL_LOG" || false

  report=$STATE_HOME/last-upgrade
  [ -f "$report" ] || false
  grep -Fqx $'status\t1' "$report"
  grep -Fqx $'result\tincomplete' "$report"
  grep -Fqx $'summary\tplanned=0 completed=1 failed=1 unavailable=1 skipped=0 waiting=0' "$report"
  grep -Fqx $'cask-failure\thomebrew\tfailed\texit:7' "$report"
  grep -Fqx $'formula-success\thomebrew\tcompleted\tupgrade' "$report"
  grep -Fqx $'store-app\tmas\tunavailable\tinteractive-required' "$report"
  [ "$(grep -Ec '^(cask-failure|formula-success|store-app)' "$report")" -eq 3 ] || false
  ! grep -Eq 'bundle|cleanup|manifest' "$report" || false
}

@test "mixed unattended dry-run invokes nothing and preserves the prior report" {
  write_mixed_homebrew_fixture
  mkdir -p "$STATE_HOME"
  printf '%s\n' 'previous report remains authoritative' >"$STATE_HOME/last-upgrade"

  run run_rig upgrade --unattended --dry-run <<< 'unused caller input'

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'cask-failure\thomebrew\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'formula-success\thomebrew\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'store-app\tmas\tunavailable\tinteractive-required' || false
  [[ "$output" == *'Summary: planned=2 completed=0 failed=0 unavailable=1 skipped=0 waiting=0'* ]] || false
  [ ! -e "$CALL_LOG" ] || false
  [ "$(cat "$STATE_HOME/last-upgrade")" = 'previous report remains authoritative' ] || false
}

@test "mixed interactive upgrade dispatches the App Store target and retains native failure" {
  write_mixed_homebrew_fixture

  run run_rig upgrade <<< 'interactive caller input'

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'cask-failure\thomebrew\tfailed\texit:7' || false
  rig_test_report_contains "$output" $'formula-success\thomebrew\tcompleted\tupgrade' || false
  rig_test_report_contains "$output" $'store-app\tmas\tcompleted\tupgrade' || false
  grep -Fqx $'mas\tupgrade 497799835' "$CALL_LOG"
  grep -Fqx $'brew-stdin\tinteractive caller input' "$CALL_LOG"
  [ "$(grep -Fc $'brew-noninteractive\tunset' "$CALL_LOG")" -eq 2 ] || false
  ! grep -Eq 'bundle|cleanup' "$CALL_LOG" || false
  [ ! -e "$STATE_HOME/last-upgrade" ] || false
}

@test "unattended belongs to upgrade alone" {
  run run_rig upgrade --unattended --dry-run </dev/null

  [ "$status" -eq 0 ]

  run run_rig upgrade --unattended --unattended </dev/null

  [ "$status" -eq 2 ]
  [[ "$output" == *'usage: rig upgrade [--profile NAME] [-n|--dry-run] [--unattended]'* ]] || false

  run run_rig apply --unattended </dev/null

  [ "$status" -eq 2 ]

  run run_rig upgrade --help </dev/null

  [ "$status" -eq 0 ]
  [[ "$output" == *'Usage: rig upgrade [--profile NAME] [-n|--dry-run] [--unattended]'* ]] || false
}

hold_operation_lock() {
  mkdir -p "$STATE_HOME/operation/fixture.lock"
  [ "$#" -eq 0 ] || printf '%s\n' "$1" >"$STATE_HOME/operation/fixture.lock/owner"
}

@test "upgrade refuses an active, stale or unknown operation lock before any provider call" {
  hold_operation_lock "pid=$$ profile=default command=apply"

  run run_rig upgrade </dev/null

  [ "$status" -eq 2 ] || false
  [[ "$output" == *"operation target 'fixture' is active; owner=pid=$$ profile=default command=apply"* ]] || false
  [[ "$output" != *'rig: upgrade'* ]] || false

  hold_operation_lock 'pid=999999 profile=default command=apply'
  run run_rig upgrade </dev/null

  [ "$status" -eq 2 ] || false
  [[ "$output" == *"operation target 'fixture' is stale; owner=pid=999999 profile=default command=apply"* ]] || false

  rm -f "$STATE_HOME/operation/fixture.lock/owner"
  run run_rig upgrade </dev/null

  [ "$status" -eq 2 ] || false
  [[ "$output" == *"operation target 'fixture' is unknown; owner=unknown"* ]] || false
  [ -d "$STATE_HOME/operation/fixture.lock" ] || false
  [ ! -e "$CALL_LOG" ] || false
  [ ! -e "$STATE_HOME/last-upgrade" ] || false

  run run_rig upgrade --dry-run </dev/null

  [ "$status" -eq 0 ] || false
  [ ! -e "$CALL_LOG" ] || false
}

@test "an unattended upgrade refused by a held operation lock records why nothing ran" {
  mkdir -p "$STATE_HOME"
  printf '%s\n' 'previous run' >"$STATE_HOME/last-upgrade"
  hold_operation_lock "pid=$$ profile=default command=apply"

  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 2 ] || false
  [ ! -e "$CALL_LOG" ] || false
  report=$STATE_HOME/last-upgrade
  grep -Fqx $'rig-last-run\t1' "$report"
  grep -Fqx $'action\tupgrade' "$report"
  grep -Fqx $'profile\tdefault' "$report"
  grep -Fqx $'platform\tfixture' "$report"
  grep -Fqx $'status\t2' "$report"
  grep -Fqx $'result\tfailed' "$report"
  grep -Fqx $'detail\toperation-lock=active owner=apply' "$report"
  grep -Fqx $'summary\tplanned=0 completed=0 failed=0 unavailable=0 skipped=0' "$report"
  [ "$(tail -n 1 "$report")" = $'TARGET\tPROVIDER\tRESULT\tDETAIL' ] || false
  ! grep -Fq -e "$STATE_HOME" -e 'pid=' -e 'previous run' "$report" || false

  hold_operation_lock 'pid=999999 profile=default command=upgrade'
  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 2 ] || false
  grep -Fqx $'detail\toperation-lock=stale owner=upgrade' "$STATE_HOME/last-upgrade"

  hold_operation_lock "pid=$$ profile=default command=/some/path"
  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 2 ] || false
  grep -Fqx $'detail\toperation-lock=active owner=unknown' "$STATE_HOME/last-upgrade"
  ! grep -Fq '/some/path' "$STATE_HOME/last-upgrade" || false
  [ -d "$STATE_HOME/operation/fixture.lock" ] || false
}

@test "a live upgrade holds the operation lock for its whole run and then releases it" {
  cat >"$FAKE_BIN/brew" <<'SCRIPT'
#!/usr/bin/env bash
case "$*" in
  'outdated --formula --verbose') printf 'brew-one\n'; exit 0 ;;
  'outdated --cask --greedy-auto-updates --verbose') printf 'brew-two\n'; exit 0 ;;
  info*) printf '[{"artifacts":[{"app":["Absent Fixture.app"]}]}]\n'; exit 0 ;;
esac
owner=free
[ ! -f "$RIG_STATE_HOME/operation/fixture.lock/owner" ] ||
  owner=$(cut -d' ' -f2- "$RIG_STATE_HOME/operation/fixture.lock/owner")
printf 'brew\t%s\t%s\n' "$*" "$owner" >>"$RIG_TEST_LOG"
SCRIPT
  chmod +x "$FAKE_BIN/brew"

  run run_rig upgrade </dev/null

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fqx $'brew\tupgrade --formula brew-one\tprofile=default command=upgrade' "$CALL_LOG"
  grep -Fqx $'brew\tupgrade --cask brew-two\tprofile=default command=upgrade' "$CALL_LOG"
  [ ! -e "$STATE_HOME/operation/fixture.lock" ] || false
  [ ! -e "$STATE_HOME/reconciliation/fixture.lock" ] || false
}

@test "an upgrade refused by a removal's operation lock names the removal" {
  hold_operation_lock "pid=$$ profile=default command=remove"

  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 2 ] || false
  [ ! -e "$CALL_LOG" ] || false
  grep -Fqx $'detail\toperation-lock=active owner=remove' "$STATE_HOME/last-upgrade"
}

write_brew_upgrade_fixture() {
  # $1 outdated formulae, $2 outdated casks, $3 the cask's info JSON
  cat >"$FAKE_BIN/brew" <<SCRIPT
#!/usr/bin/env bash
case "\$*" in
  'outdated --formula --verbose') printf '%s' "$1"; exit 0 ;;
  'outdated --cask --greedy-auto-updates --verbose') printf '%s' "$2"; exit 0 ;;
  'info --cask --json=v2 brew-two') printf '%s\\n' '$3'; exit 0 ;;
esac
printf 'brew\\t%s\\n' "\$*" >>"\$RIG_TEST_LOG"
SCRIPT
  chmod +x "$FAKE_BIN/brew"
}

@test "upgrade plans only what Homebrew reports outdated and marks the rest current" {
  write_brew_upgrade_fixture $'brew-one\n' '' '[{"artifacts":[{"app":["Absent Fixture.app"]}]}]'

  run run_rig upgrade --dry-run

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'brew-one\thomebrew\tplanned\tupgrade' || false
  rig_test_report_contains "$output" $'brew-two\thomebrew\tskipped\tcurrent' || false

  run run_rig upgrade

  [ "$status" -eq 0 ]
  grep -Fqx $'brew\tupgrade --formula brew-one' "$CALL_LOG"
  ! grep -Fq -- '--cask' "$CALL_LOG" || false
}

@test "a cask whose app is open waits for the person and is never upgraded" {
  local app_dir pid
  app_dir=$BATS_TEST_TMPDIR/Open\ Fixture.app/Contents/MacOS
  mkdir -p "$app_dir"
  printf '#!/bin/sh\nsleep 60\n' >"$app_dir/open-fixture"
  chmod +x "$app_dir/open-fixture"
  "$app_dir/open-fixture" &
  pid=$!
  write_brew_upgrade_fixture '' $'brew-two\n' '[{"artifacts":[{"app":["Open Fixture.app"]}]}]'

  run run_rig upgrade
  local text_status=$status text_output=$output
  run run_rig upgrade --format json
  kill "$pid"
  wait "$pid" 2>/dev/null || true

  [ "$text_status" -eq 0 ] || { printf '%s\n' "$text_output" >&3; false; }
  rig_test_report_contains "$text_output" $'brew-two\thomebrew\twaiting\tapp-open:Open Fixture.app' || false
  [[ "$text_output" == *'waiting=1'* ]] || false
  ! grep -Fq -- 'upgrade --cask' "$CALL_LOG" 2>/dev/null || false
  [[ "$output" == *'"waiting"'* ]] || false
  [[ "$output" == *'app-open:Open Fixture.app'* ]] || false
}

@test "a cask whose installer needs a person waits for them" {
  write_brew_upgrade_fixture '' $'brew-two\n' '[{"artifacts":[{"pkg":["Fixture.pkg"]}]}]'

  run run_rig upgrade --unattended </dev/null

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'brew-two\thomebrew\twaiting\tinstaller-needs-person' || false
  ! grep -Fq -- 'upgrade --cask' "$CALL_LOG" 2>/dev/null || false
}

@test "upgrade runs nothing for Homebrew when its outdated list cannot be read" {
  printf '#!/bin/sh\nexit 99\n' >"$FAKE_BIN/brew"

  run run_rig upgrade

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'brew-one\thomebrew\tunavailable\toutdated-check-failed' || false
}

@test "upgrade reinstalls a uv tool whose interpreter has gone instead of upgrading it" {
  mkdir -p "$BATS_TEST_TMPDIR/uv-tools/ruff/bin"
  ln -s "$BATS_TEST_TMPDIR/gone/python3" "$BATS_TEST_TMPDIR/uv-tools/ruff/bin/python"
  cat >"$FAKE_BIN/uv" <<SCRIPT
#!/usr/bin/env bash
[ "\$*" != 'tool dir' ] || { printf '%s\\n' '$BATS_TEST_TMPDIR/uv-tools'; exit 0; }
if [ "\$*" = 'tool list' ]; then
  ! grep -q 'tool install --reinstall' "\$RIG_TEST_LOG" 2>/dev/null || printf '%s\\n' 'ruff v1.0.0' '- ruff'
  exit 0
fi
printf 'uv\\t%s\\n' "\$*" >>"\$RIG_TEST_LOG"
SCRIPT
  chmod +x "$FAKE_BIN/uv"

  run run_rig upgrade

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'ruff\tuv\tcompleted\tupgrade' || false
  grep -Fqx $'uv\ttool install --reinstall --python-preference only-managed ruff[format]' "$CALL_LOG"
  ! grep -Fq 'tool upgrade ruff' "$CALL_LOG" || false
}

# A uv, mise and npm fixture whose installed versions live in files beside it.
# $1 is what each upgrade does to the version: keep, bump or fail:STATUS. A
# version file holding `absent` makes that tool missing to every read.
write_versioned_fixture() {
  local effect=$1 manager

  for manager in uv mise npm; do
    printf '%s\n' 1.0.0 >"$FAKE_BIN/$manager.version"
    cat >"$FAKE_BIN/$manager" <<SCRIPT
#!/usr/bin/env bash
version=\$(cat "$FAKE_BIN/$manager.version")
case "$manager:\$*" in
  'uv:tool dir') exit 0 ;;
  'uv:tool list')
    [ "\$version" = absent ] || printf '%s\n' "ruff v\$version" '- ruff'
    exit 0 ;;
  mise:which*)
    [ "\$version" != absent ] || exit 1
    printf '%s\n' "/fixture/mise/installs/node/\$version/bin/node"
    exit 0 ;;
  npm:list*)
    [ "\$version" != absent ] || exit 1
    printf '%s\n' /fixture/lib "\\\`-- typescript@\$version"
    exit 0 ;;
esac
printf '%s\t%s\n' "$manager" "\$*" >>"\$RIG_TEST_LOG"
cat "$FAKE_BIN/$manager.says" 2>/dev/null
case "$effect" in
  bump) [ "\$version" = absent ] || printf '%s\n' 2.0.0 >"$FAKE_BIN/$manager.version" ;;
  fail:*) exit ${effect#fail:} ;;
esac
exit 0
SCRIPT
    chmod +x "$FAKE_BIN/$manager"
  done
}

@test "an upgrade that leaves the installed version alone is skipped as current" {
  write_versioned_fixture keep
  # mise's own words on sol when nothing was newer.
  printf '%s\n' 'mise All tools are up to date' >"$FAKE_BIN/mise.says"

  run run_rig upgrade

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'ruff\tuv\tskipped\tcurrent' || false
  rig_test_report_contains "$output" $'node\tmise\tskipped\tcurrent' || false
  rig_test_report_contains "$output" $'typescript\tnpm\tskipped\tcurrent' || false
  grep -Fqx $'mise\tupgrade node' "$CALL_LOG"
  ! grep -Eq '"item": "(ruff|node|typescript)"' "$STATE_HOME/last-upgrade.json" || false
}

@test "an upgrade that changes the installed version is completed" {
  write_versioned_fixture bump

  run run_rig upgrade

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'ruff\tuv\tcompleted\tupgrade' || false
  rig_test_report_contains "$output" $'node\tmise\tcompleted\tupgrade' || false
  rig_test_report_contains "$output" $'typescript\tnpm\tcompleted\tupgrade' || false
  grep -Fq '"item": "node", "provider": "mise", "type": "mise"' "$STATE_HOME/last-upgrade.json"
}

@test "an upgrade of a tool the manager does not have fails as not installed" {
  write_versioned_fixture keep
  printf '%s\n' absent >"$FAKE_BIN/uv.version"
  printf '%s\n' absent >"$FAKE_BIN/mise.version"

  run run_rig upgrade

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'ruff\tuv\tfailed\tnot-installed' || false
  rig_test_report_contains "$output" $'node\tmise\tfailed\tnot-installed' || false
  rig_test_report_contains "$output" $'typescript\tnpm\tskipped\tcurrent' || false
  grep -Fq '"reason": "not-installed"' "$STATE_HOME/last-upgrade.json"
  grep -Fq '"command": "rig apply"' "$STATE_HOME/last-upgrade.json"
}

@test "a native upgrade that exits nonzero still fails with its exit status" {
  write_versioned_fixture fail:4

  run run_rig upgrade

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'ruff\tuv\tfailed\texit:4' || false
  rig_test_report_contains "$output" $'node\tmise\tfailed\texit:4' || false
  rig_test_report_contains "$output" $'typescript\tnpm\tfailed\texit:4' || false
}

write_brew_all_fixture() {
  # $1 outdated formulae, $2 outdated casks (brew --verbose lines); every cask
  # is an app named after the cask unless $3 names a cask with a pkg installer
  cat >"$FAKE_BIN/brew" <<SCRIPT
#!/usr/bin/env bash
case "\$*" in
  'outdated --formula --verbose') printf '%s' '$1'; exit 0 ;;
  'outdated --cask --greedy-auto-updates --verbose') printf '%s' '$2'; exit 0 ;;
  'info --cask --json=v2 $3') printf '[{"artifacts":[{"pkg":["Fixture.pkg"]}]}]\\n'; exit 0 ;;
  'info --cask --json=v2 '*) printf '[{"artifacts":[{"app":["%s.app"]}]}]\\n' "\${4}"; exit 0 ;;
esac
printf 'brew\\t%s\\n' "\$*" >>"\$RIG_TEST_LOG"
case "\$*" in
  'upgrade --formula broken-lib') exit 5 ;;
esac
SCRIPT
  chmod +x "$FAKE_BIN/brew"
}

start_open_app() {
  # $1 the app's name without .app; sets OPEN_APP_PID
  local dir
  dir=$BATS_TEST_TMPDIR/$1.app/Contents/MacOS
  mkdir -p "$dir"
  printf '#!/bin/sh\nsleep 60\n' >"$dir/$1"
  chmod +x "$dir/$1"
  "$dir/$1" &
  OPEN_APP_PID=$!
}

@test "upgrade also upgrades outdated formulae and casks nobody declared" {
  write_brew_all_fixture $'brew-one (1.0) < 1.1\nother-lib (2.0) < 2.1\n' $'brew-two (3.0) != 3.1\nother-app (4.0) != 4.1\n' ''

  run run_rig upgrade --dry-run

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'other-lib\thomebrew\tplanned\tupgrade-undeclared' || false
  rig_test_report_contains "$output" $'other-app\thomebrew\tplanned\tupgrade-undeclared' || false
  [ ! -e "$CALL_LOG" ]
  [ ! -e "$STATE_HOME/last-upgrade.json" ] || false

  run run_rig upgrade

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fqx $'brew\tupgrade --formula other-lib' "$CALL_LOG"
  grep -Fqx $'brew\tupgrade --cask other-app' "$CALL_LOG"
  ! grep -Eq 'cleanup|autoremove' "$CALL_LOG" || false
}

@test "the result file names what completed and what waits, with versions and what to do" {
  local file
  start_open_app open-fixture
  write_brew_all_fixture $'brew-one (1.0) < 1.1\nbroken-lib (2.0) < 2.1\n' $'open-fixture (3.0) != 3.1\nneeds-pkg (4.0) != 4.1\n' needs-pkg

  run run_rig upgrade --unattended </dev/null
  kill "$OPEN_APP_PID"
  wait "$OPEN_APP_PID" 2>/dev/null || true

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  file=$STATE_HOME/last-upgrade.json
  [ -f "$file" ] || false
  grep -Fq '"schema": 1' "$file"
  grep -Eq '"finished_at": "[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z"' "$file"
  grep -Fq '"host": "' "$file"
  grep -Fq '"item": "brew-one", "provider": "homebrew", "type": "formula", "from": "1.0", "to": "1.1"' "$file"
  grep -Fq '"item": "needs-pkg"' "$file"
  grep -Fq '"kind": "installer-password"' "$file"
  grep -Fq '"command": "brew upgrade --cask needs-pkg"' "$file"
  grep -Fq '"item": "open-fixture"' "$file"
  grep -Fq '"kind": "open-app"' "$file"
  grep -Fq '"item": "broken-lib"' "$file"
  grep -Fq '"kind": "failure"' "$file"
  grep -Fq '"reason": "exit:5"' "$file"
  grep -Fq '"from": "2.0", "to": "2.1"' "$file"
  ! grep -Fq 'upgrade --cask open-fixture' "$CALL_LOG" || false
}

run_rig_macos() {
  env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$STATE_HOME" \
    RIG_PLATFORM=macos RIG_TEST_LOG="$CALL_LOG" PATH="$FAKE_BIN:$PATH" "$RIG" "$@"
}

@test "an open self-updating app waits and a closed one is upgraded" {
  local file
  sed 's/^tools = \[/tools = ["self-cask", /' "$CONFIG_HOME/rig.toml" >"$BATS_TEST_TMPDIR/rig.toml.new"
  cat >>"$BATS_TEST_TMPDIR/rig.toml.new" <<EOF

[tool.self-cask]
updates = "self"
name = "Self Cask"
category = "core"
purpose = "A self-updating application"
rationale = "Exercise the greedy cask list"
platforms = ["macos"]
artifacts = ["$BATS_TEST_TMPDIR/Self Cask.app"]
install.provider = "homebrew"
install.kind = "cask"
install.locator = "self-cask"
EOF
  mv "$BATS_TEST_TMPDIR/rig.toml.new" "$CONFIG_HOME/rig.toml"
  write_brew_all_fixture '' $'self-cask (1.0) != 2.0\n' ''

  run run_rig_macos upgrade --unattended </dev/null

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fqx $'brew\tupgrade --cask self-cask' "$CALL_LOG"
  rig_test_report_contains "$output" $'self-cask\thomebrew\tcompleted\tupgrade' || false

  : >"$CALL_LOG"
  start_open_app self-cask
  write_brew_all_fixture '' $'self-cask (2.0) != 3.0\n' ''
  run run_rig_macos upgrade --unattended </dev/null
  kill "$OPEN_APP_PID"
  wait "$OPEN_APP_PID" 2>/dev/null || true

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'self-cask\thomebrew\twaiting\tapp-open:self-cask.app' || false
  ! grep -Fq 'upgrade --cask self-cask' "$CALL_LOG" || false
  file=$STATE_HOME/last-upgrade.json
  grep -Fq '"kind": "open-app"' "$file"
  grep -Fq '"label": "self-cask is open"' "$file"
}

@test "an App Store row waits as interactive-app-store in the result file" {
  sed 's/^tools = \[/tools = ["store-app", /' "$CONFIG_HOME/rig.toml" >"$BATS_TEST_TMPDIR/rig.toml.new"
  cat >>"$BATS_TEST_TMPDIR/rig.toml.new" <<'EOF'

[tool.store-app]
name = "Store App"
category = "core"
purpose = "An App Store application"
rationale = "Unattended runs leave App Store interaction to a person"
platforms = ["any"]
install.provider = "mas"
install.kind = "app"
install.locator = "497799835"
EOF
  mv "$BATS_TEST_TMPDIR/rig.toml.new" "$CONFIG_HOME/rig.toml"
  printf '#!/bin/sh\n[ "$1" != outdated ] || printf "497799835  Store App  (1.0 -> 2.0)\\n"\nexit 0\n' >"$FAKE_BIN/mas"
  chmod +x "$FAKE_BIN/mas"

  run run_rig upgrade --unattended </dev/null

  grep -Fq '"kind": "interactive-app-store"' "$STATE_HOME/last-upgrade.json"
  grep -Fq '"command": "mas upgrade"' "$STATE_HOME/last-upgrade.json"
}

@test "upgrade JSON carries the same waiting and completed rows as the result file" {
  start_open_app self-cask
  write_brew_all_fixture '' $'self-cask (2.0) != 3.0\n' ''
  run run_rig_macos upgrade --unattended --json </dev/null
  kill "$OPEN_APP_PID"
  wait "$OPEN_APP_PID" 2>/dev/null || true

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  [[ "$output" == *'"upgrade":{"waiting":[{"item": "self-cask"'* ]] || false
  [[ "$output" == *'"kind": "open-app"'* ]] || false
  [[ "$output" == *'"from": "2.0", "to": "3.0"'* ]] || false
  [[ "$output" == *'"completed":['* ]] || false
  grep -Fq '"from": "2.0", "to": "3.0"' "$STATE_HOME/last-upgrade.json"
}
