#!/usr/bin/env bats
# A running launchd service that names a tool through its subject `tool` never
# keeps running a version of that tool older than the one installed (RIG-ORCH-048).

setup() {
  source "$BATS_TEST_DIRNAME/helpers/isolate.bash"
  rig_test_isolate
  RIG=${RIG_TEST_EXECUTABLE:-$BATS_TEST_DIRNAME/../bin/rig}
  CONFIG_HOME=$BATS_TEST_TMPDIR/config
  TEST_HOME=$BATS_TEST_TMPDIR/home
  STATE_HOME=$BATS_TEST_TMPDIR/state
  FAKE_BIN=$BATS_TEST_TMPDIR/bin
  CELLAR=$BATS_TEST_TMPDIR/cellar
  CALL_LOG=$BATS_TEST_TMPDIR/calls
  LAUNCHD_LOG=$BATS_TEST_TMPDIR/launchd-log
  LAUNCHD_PIDFILE=$BATS_TEST_TMPDIR/launchd-pid
  PS_ETIME=$BATS_TEST_TMPDIR/ps-etime
  mkdir -p "$CONFIG_HOME" "$TEST_HOME/Library/LaunchAgents" "$FAKE_BIN" "$CELLAR/1.0"
  : >"$CALL_LOG"
  : >"$LAUNCHD_LOG"
  printf '%s\n' 4242 >"$LAUNCHD_PIDFILE"
  write_brew
  write_launchctl
  write_ps
  write_config
}

write_brew() {
  cat >"$FAKE_BIN/brew" <<'SCRIPT'
#!/usr/bin/env bash
case "$*" in
  '--cellar daemon-tool') printf '%s\n' "$CELLAR"; exit 0 ;;
  'outdated --formula --verbose') printf '%s' "${BREW_OUTDATED:-}"; exit 0 ;;
  'outdated --cask --greedy-auto-updates --verbose') exit 0 ;;
esac
printf 'brew\t%s\n' "$*" >>"$CALL_LOG"
SCRIPT
  chmod +x "$FAKE_BIN/brew"
}

# The stub keeps one job, loaded with a pid; bootout unloads it and bootstrap
# loads it again under the next pid.
write_launchctl() {
  cat >"$FAKE_BIN/launchctl" <<'SCRIPT'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$LAUNCHD_LOG"
verb=$1
shift
case "$verb" in
  print)
    [ -s "$LAUNCHD_PIDFILE" ] || { printf 'Could not find service\n' >&2; exit 3; }
    printf 'loaded = true\n\tpid = %s\n' "$(<"$LAUNCHD_PIDFILE")"
    ;;
  bootout) : >"$LAUNCHD_PIDFILE" ;;
  bootstrap)
    [ "${LAUNCHD_BOOTSTRAP_FAIL:-0}" -eq 0 ] || exit 5
    printf '%s\n' 5151 >"$LAUNCHD_PIDFILE" ;;
  *) exit 64 ;;
esac
SCRIPT
  chmod +x "$FAKE_BIN/launchctl"
}

write_ps() {
  cat >"$FAKE_BIN/ps" <<'SCRIPT'
#!/usr/bin/env bash
# Answers `ps -o etime= -p PID`: the old process is old, the restarted one new.
case "$4" in
  4242) cat "$PS_ETIME" ;;
  5151) printf '   00:05\n' ;;
  *) exit 1 ;;
esac
SCRIPT
  chmod +x "$FAKE_BIN/ps"
  printf '%s\n' '10-04:00:00' >"$PS_ETIME"
}

write_config() {
  cat >"$CONFIG_HOME/rig.toml" <<'TOML'
[rig]
schema = 1
default-profile = "default"

[category.core]
name = "Core"
purpose = "Exercise stale services"

[tool.daemon-tool]
name = "Daemon tool"
category = "core"
purpose = "A tool whose daemon outlives an upgrade"
rationale = "Fixture"
platforms = ["macos"]
install.provider = "homebrew"
install.kind = "formula"
install.locator = "daemon-tool"
install.platforms = ["macos"]

[service.daemon]
name = "Daemon"
purpose = "Keep the daemon running."
rationale = "Fixture"
provider = "launchd"
locator = "example.test.daemon"
platforms = ["macos"]
desired-state = "running"
tool = "daemon-tool"
program = ["/usr/bin/true"]

[service.unlinked]
name = "Unlinked"
purpose = "A service with no subject tool."
rationale = "Fixture"
provider = "launchd"
locator = "example.test.unlinked"
platforms = ["macos"]
desired-state = "running"
program = ["/usr/bin/true"]

[profile.default]
tools = ["daemon-tool"]
services = ["daemon", "unlinked"]
TOML
}

# Set the keg's modification time to SECONDS ago.
age_keg() {
  local when
  when=$(date -v-"$1"S +%Y%m%d%H%M.%S 2>/dev/null) || when=$(date -d "-$1 seconds" +%Y%m%d%H%M.%S)
  touch -t "$when" "$CELLAR/1.0"
}

run_rig() {
  env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$STATE_HOME" \
    RIG_PLATFORM=macos RIG_LAUNCHCTL="$FAKE_BIN/launchctl" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_PS_COMMAND="$FAKE_BIN/ps" RIG_LAUNCHD_RESTART_TIMEOUT=3 RIG_LAUNCHD_UNLOAD_TIMEOUT=3 \
    CELLAR="$CELLAR" CALL_LOG="$CALL_LOG" LAUNCHD_LOG="$LAUNCHD_LOG" \
    LAUNCHD_PIDFILE="$LAUNCHD_PIDFILE" PS_ETIME="$PS_ETIME" BREW_OUTDATED="${BREW_OUTDATED:-}" \
    LAUNCHD_BOOTSTRAP_FAIL="${LAUNCHD_BOOTSTRAP_FAIL:-0}" \
    PATH="$FAKE_BIN:$PATH" "$RIG" "$@"
}

# Let Rig render its own plists, so the services observe as present, then put
# the fixture back as it was: the daemon running as the old process, nothing logged.
install_plist() {
  run_rig apply --scope resources >/dev/null 2>&1
  printf '%s\n' 4242 >"$LAUNCHD_PIDFILE"
  : >"$LAUNCHD_LOG"
  : >"$CALL_LOG"
}

@test "doctor flags a service that started before its tool last changed and stays read-only" {
  age_keg 60
  install_plist
  run run_rig doctor --format json
  [[ "$output" == *'stale (started-before-tool-change:daemon-tool)'* ]] || { printf '%s\n' "$output" >&3; false; }
  [[ "$output" == *'action=run-rig-upgrade'* ]] || false
  ! grep -Eq '^(bootout|bootstrap|kickstart)' "$LAUNCHD_LOG" || false
  ! grep -Eq 'upgrade|install|cleanup' "$CALL_LOG" || false
}

@test "doctor does not flag a service that started after its tool last changed" {
  age_keg 864000
  install_plist
  printf '%s\n' '00:30' >"$PS_ETIME"
  run run_rig doctor
  ! [[ "$output" == *'started-before-tool-change'* ]] || { printf '%s\n' "$output" >&3; false; }
}

@test "doctor leaves a service with no subject tool, or an unobservable tool, alone" {
  age_keg 60
  install_plist
  run run_rig doctor
  ! [[ "$output" == *'service.unlinked: stale'* ]] || false
  rm -rf "$CELLAR"
  run run_rig doctor
  ! [[ "$output" == *'started-before-tool-change'* ]] || false
}

@test "upgrade restarts a stale service gracefully and reports the row" {
  age_keg 60
  install_plist
  BREW_OUTDATED=$'daemon-tool (1.0) < 1.1\n' run run_rig upgrade
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'service.daemon\tlaunchd\tcompleted\trestart-after:daemon-tool' || false
  grep -Fqx 'bootout gui/test/example.test.daemon' "$LAUNCHD_LOG"
  grep -Fq "bootstrap gui/test $TEST_HOME/Library/LaunchAgents/example.test.daemon.plist" "$LAUNCHD_LOG"
  ! grep -q kickstart "$LAUNCHD_LOG" || false
  [ "$(<"$LAUNCHD_PIDFILE")" = 5151 ]
}

@test "a repeated upgrade does not restart a service that is already current" {
  age_keg 60
  install_plist
  run run_rig upgrade
  [ "$status" -eq 0 ]
  [ "$(grep -c '^bootout ' "$LAUNCHD_LOG")" -eq 1 ]
  # The restarted process (five seconds old) is newer than the tool.
  age_keg 600
  run run_rig upgrade
  [ "$status" -eq 0 ]
  [ "$(grep -c '^bootout ' "$LAUNCHD_LOG")" -eq 1 ]
}

@test "upgrade dry-run lists the restart and changes nothing" {
  age_keg 60
  install_plist
  run run_rig upgrade --dry-run
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  rig_test_report_contains "$output" $'service.daemon\tlaunchd\tplanned\trestart-after:daemon-tool' || false
  ! grep -Eq '^(bootout|bootstrap)' "$LAUNCHD_LOG" || false
}

@test "upgrade dry-run plans the restart of a fresh service whose tool is about to upgrade" {
  age_keg 864000
  install_plist
  printf '%s\n' '00:30' >"$PS_ETIME"
  BREW_OUTDATED=$'daemon-tool (1.0) < 1.1\n' run run_rig upgrade --dry-run
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'service.daemon\tlaunchd\tplanned\trestart-after:daemon-tool' || false
}

@test "a restart that cannot load the job again fails the run and is reported" {
  age_keg 60
  install_plist
  LAUNCHD_BOOTSTRAP_FAIL=1 run run_rig upgrade
  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'service.daemon\tlaunchd\tfailed\trestart-failed:bootstrap-failed' || false
}

@test "an unattended upgrade restarts the stale service and records the row" {
  age_keg 60
  install_plist
  run run_rig upgrade --unattended
  [ "$status" -eq 0 ] || { printf '%s\n' "$output" >&3; false; }
  grep -rFq $'service.daemon\tlaunchd\tcompleted\trestart-after:daemon-tool' "$STATE_HOME"
}
