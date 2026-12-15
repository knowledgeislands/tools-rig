#!/usr/bin/env bats

# An unattended upgrade leaves an App Store application to a person only when
# `mas outdated` lists it; current or unavailable rows never wait.

setup() {
  source "$BATS_TEST_DIRNAME/helpers/isolate.bash"
  rig_test_isolate
  RIG=${RIG_TEST_EXECUTABLE:-$BATS_TEST_DIRNAME/../bin/rig}
  export RIG_CONFIG_HOME=$BATS_TEST_TMPDIR/config
  export RIG_STATE_HOME=$BATS_TEST_TMPDIR/state
  mkdir -p "$RIG_CONFIG_HOME"
  write_store_config
}

write_store_config() {
  local id name
  {
    printf '[rig]\nschema = 1\ndefault-profile = "default"\n\n'
    printf '[category.core]\nname = "Core"\npurpose = "Exercise App Store upgrades"\n\n'
    for id in 111 222 333; do
      name=app-$id
      printf '[tool.%s]\nname = "%s"\ncategory = "core"\npurpose = "An App Store application"\n' "$name" "$name"
      printf 'rationale = "Only an outdated one waits for a person"\nplatforms = ["any"]\n'
      printf 'install.provider = "mas"\ninstall.kind = "app"\ninstall.locator = "%s"\n\n' "$id"
    done
    printf '[profile.default]\ntools = ["app-111", "app-222", "app-333"]\n'
  } >"$RIG_CONFIG_HOME/rig.toml"
}

waiting_block() {
  # The text of the waiting array in last-upgrade.json.
  awk '/"waiting": \[/{p=1} p{print} p&&/\]/{exit}' "$RIG_STATE_HOME/last-upgrade.json"
}

@test "only the App Store application mas lists as outdated waits for a person" {
  rig_test_provider mas
  rig_test_provider_response mas 'outdated' 0 '222  App 222  (1.0 -> 2.0)'

  run "$RIG" upgrade --unattended </dev/null

  [ "$status" -eq 1 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'app-222\tmas\tunavailable\tinteractive-required' || false
  rig_test_report_contains "$output" $'app-111\tmas\tskipped\tcurrent' || false
  rig_test_report_contains "$output" $'app-333\tmas\tskipped\tcurrent' || false
  [ "$(grep -c '^mas|outdated$' "$RIG_TEST_PROVIDER_LOG")" -eq 1 ] || false
  ! grep -q 'upgrade' "$RIG_TEST_PROVIDER_LOG" || false
  block=$(waiting_block)
  [[ "$block" == *'"item": "app-222"'* ]] || false
  [[ "$block" == *'"kind": "interactive-app-store"'* ]] || false
  [[ "$block" == *'"from": "1.0", "to": "2.0"'* ]] || false
  [[ "$block" != *app-111* ]] || false
  [[ "$block" != *app-333* ]] || false
}

@test "nothing waits when mas lists nothing outdated" {
  rig_test_provider mas
  rig_test_provider_response mas 'outdated' 0 -

  run "$RIG" upgrade --unattended </dev/null

  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'app-111\tmas\tskipped\tcurrent' || false
  [[ "$output" == *'waiting=0'* ]] || false
  [ -f "$RIG_STATE_HOME/last-upgrade.json" ] || false
  grep -Fq '"waiting": []' "$RIG_STATE_HOME/last-upgrade.json"
}

@test "an unavailable mas does not make any application wait" {
  rig_test_provider mas
  rig_test_provider_response mas 'outdated' 1 'not signed in'

  run "$RIG" upgrade --unattended </dev/null

  [ -f "$RIG_STATE_HOME/last-upgrade.json" ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'app-111\tmas\tunavailable\toutdated-check-failed' || false
  grep -Fq '"waiting": []' "$RIG_STATE_HOME/last-upgrade.json"
  ! grep -q 'upgrade' "$RIG_TEST_PROVIDER_LOG" || false
}

@test "a missing mas executable does not make any application wait" {
  run "$RIG" upgrade --unattended </dev/null

  [ -f "$RIG_STATE_HOME/last-upgrade.json" ] || { printf '%s\n' "$output" >&3; false; }
  grep -Fq '"waiting": []' "$RIG_STATE_HOME/last-upgrade.json"
}
