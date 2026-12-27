#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/helpers/isolate.bash"
  rig_test_isolate
  RIG=$BATS_TEST_DIRNAME/../bin/rig
  CONFIG_HOME=$BATS_TEST_TMPDIR/config-$BATS_TEST_NUMBER
  TEST_HOME=$BATS_TEST_TMPDIR/home-$BATS_TEST_NUMBER
  mkdir -p "$CONFIG_HOME/conf.d" "$TEST_HOME"
  DEFAULT_LSOF=$BATS_TEST_TMPDIR/default-lsof-$BATS_TEST_NUMBER
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' >"$DEFAULT_LSOF"
  chmod +x "$DEFAULT_LSOF"
  export RIG_LSOF_COMMAND=$DEFAULT_LSOF
  source "$BATS_TEST_DIRNAME/helpers/large-catalogue-fixture.bash"
  source "$BATS_TEST_DIRNAME/helpers/toml-parser.bash"
}

@test "test isolation contains default state and destructive adapters" {
  [ "$HOME" = "$BATS_TEST_TMPDIR/isolated-home" ] || false
  [ -z "${XDG_STATE_HOME+x}" ] || false
  [ -z "${RIG_STATE_HOME+x}" ] || false
  [ "$RIG_LAUNCHCTL" = "$BATS_TEST_TMPDIR/isolated-launchctl" ] || false
  [ "$RIG_DEFAULTS" = "$BATS_TEST_TMPDIR/isolated-defaults" ] || false
  [ "$RIG_DOCKUTIL" = "$BATS_TEST_TMPDIR/isolated-dockutil" ] || false
  [ "$RIG_KILLALL" = "$BATS_TEST_TMPDIR/isolated-killall" ] || false
  [ "$RIG_LAUNCHD_DOMAIN" = gui/rig-test ] || false
  [ "$RIG_PLATFORM" = macos ] || false
  [ "$PATH" = "$RIG_TEST_PROVIDER_BIN:/usr/bin:/bin" ] || false
  [ ! -e "$RIG_TEST_PROVIDER_BIN/brew" ] || false
  [ "$RIG_APPLICATION_ROOTS" = "$BATS_TEST_TMPDIR/applications" ] || false
  [ "$RIG_PLUTIL" = "$BATS_TEST_TMPDIR/isolated-plutil" ] || false

  run "$RIG" doctor --verbose
  [ "$status" -eq 1 ] || false
  [[ "$output" == *"State home: $BATS_TEST_TMPDIR/isolated-home/.local/state/rig"* ]] || false
}

@test "apply target selects exact tools and rejects unknown entries before dispatch" {
  write_orchestration_config
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --target independent
  [ "$status" -eq 0 ] || false
  rig_test_report_contains "$output" $'independent\trunner\tcompleted\t-\ttarget' || false
  grep -Fqx 'CALL=apply:independent:present' "$ORCHESTRATION_LOG" || false
  ! grep -Fq 'CALL=apply:app:' "$ORCHESTRATION_LOG" || false
  ! grep -Fq 'CALL=apply:base:' "$ORCHESTRATION_LOG" || false

  : >"$ORCHESTRATION_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --target app --target independent
  [ "$status" -eq 0 ] || false
  rig_test_report_contains "$output" $'app\trunner\tcompleted\t-\ttarget' || false
  rig_test_report_contains "$output" $'independent\trunner\tcompleted\t-\ttarget' || false
  ! rig_test_report_contains "$output" $'base\trunner\tcompleted' || false
  [ "$(grep -Fc 'CALL=apply:app:present' "$ORCHESTRATION_LOG")" -eq 1 ] || false
  [ "$(grep -Fc 'CALL=apply:independent:present' "$ORCHESTRATION_LOG")" -eq 1 ] || false
  ! grep -Fq 'CALL=apply:base:' "$ORCHESTRATION_LOG" || false

  : >"$ORCHESTRATION_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --target absent
  [ "$status" -eq 2 ] || false
  [[ "$output" == *"unknown target 'absent' in profile 'default'"* ]] || false
  [ ! -s "$ORCHESTRATION_LOG" ] || false
}

@test "apply target includes an absent prerequisite as its own row" {
  local rewritten
  write_orchestration_config
  rewritten=$BATS_TEST_TMPDIR/target-config
  awk '
    /^\[tool.base\]$/ { in_base = 1; print; next }
    /^\[/ { in_base = 0 }
    in_base && $0 == "install.locator = \"present\"" {
      print "install.locator = \"missing\""
      next
    }
    { print }
  ' "$CONFIG_HOME/rig.toml" >"$rewritten"
  mv "$rewritten" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --target app
  [ "$status" -eq 0 ] || false
  rig_test_report_contains "$output" $'base\trunner\tcompleted\t-\tdependency' || false
  rig_test_report_contains "$output" $'app\trunner\tcompleted\t-\ttarget' || false
  [ "$(grep -Fc 'CALL=apply:base:missing' "$ORCHESTRATION_LOG")" -eq 1 ] || false
  [ "$(grep -Fc 'CALL=apply:app:present' "$ORCHESTRATION_LOG")" -eq 1 ] || false
}

@test "tool-only target takes the operation lock but never the resource reconciliation lock" {
  local state_home
  write_resource_fixture
  state_home=$BATS_TEST_TMPDIR/target-state
  mkdir -p "$state_home/reconciliation/macos.lock"
  printf 'pid=%s profile=default command=other\n' "$$" >"$state_home/reconciliation/macos.lock/owner"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RIG_PLATFORM=macos RESOURCE_LOG="$RESOURCE_LOG" "$RIG" apply --target base
  [ "$status" -eq 0 ] || false
  rig_test_report_contains "$output" $'base\t-\tskipped\tcatalogue-only\ttarget' || false
  [ ! -s "$RESOURCE_LOG" ] || false
  [ -d "$state_home/reconciliation/macos.lock" ] || false
  [ ! -e "$state_home/operation/macos.lock" ] || false

  mkdir -p "$state_home/operation/macos.lock"
  printf 'pid=%s profile=default command=upgrade\n' "$$" >"$state_home/operation/macos.lock/owner"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RIG_PLATFORM=macos RESOURCE_LOG="$RESOURCE_LOG" "$RIG" apply --target base
  [ "$status" -eq 2 ] || false
  [[ "$output" == *"operation target 'macos' is active"* ]] || false
}

@test "resource target applies one resource and records only its receipt" {
  local state_home
  write_resource_fixture
  state_home=$BATS_TEST_TMPDIR/target-state
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RIG_PLATFORM=macos RESOURCE_LOG="$RESOURCE_LOG" "$RIG" apply --target scheduled-job:morning
  [ "$status" -eq 0 ] || false
  rig_test_report_contains "$output" $'morning\tscheduled-job\trunner\tcompleted' || false
  ! rig_test_report_contains "$output" $'daemon\tservice\trunner\tcompleted' || false
  grep -Fq 'apply-resource' "$RESOURCE_LOG" || false
  ! grep -Fq 'daemon' "$RESOURCE_LOG" || false
  grep -Fq $'runner\tscheduled-job\tmorning\texample.test.morning' \
    "$state_home/resources/macos.tsv" || false
  ! grep -Fq $'runner\tservice\tdaemon\t' "$state_home/resources/macos.tsv" || false
}

@test "resource target brings in a missing resource prerequisite first" {
  local rewritten
  write_resource_fixture
  rewritten=$BATS_TEST_TMPDIR/target-resource-config
  awk '
    $0 == "requires = [\"base\"]" { next }
    /^\[scheduled-job.morning\]$/ {
      print
      print "depends-on = [\"service:daemon\"]"
      next
    }
    { print }
  ' "$CONFIG_HOME/rig.toml" >"$rewritten"
  mv "$rewritten" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RESOURCE_LOG="$RESOURCE_LOG" RESOURCE_MISSING_ID=daemon \
    "$RIG" apply --target scheduled-job:morning
  [ "$status" -eq 0 ] || false
  rig_test_report_contains "$output" $'daemon\tservice\trunner\tcompleted\treconciled:example.test.daemon\tdependency' || false
  rig_test_report_contains "$output" $'morning\tscheduled-job\trunner\tcompleted\treconciled:example.test.morning\ttarget' || false
  [ "$(grep -Fc 'apply-resource' "$RESOURCE_LOG")" -eq 2 ] || false
}

@test "targeted resource receipt keeps earlier declared resources" {
  local state_home
  write_resource_fixture
  state_home=$BATS_TEST_TMPDIR/target-state
  mkdir -p "$state_home/resources"
  printf '%s\t%s\t%s\t%s\n' runner service daemon example.test.daemon \
    >"$state_home/resources/macos.tsv"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RIG_PLATFORM=macos RESOURCE_LOG="$RESOURCE_LOG" "$RIG" apply --target scheduled-job:morning
  [ "$status" -eq 0 ] || false
  ! rig_test_report_contains "$output" $'daemon\tservice\trunner\tcompleted' || false
  grep -Fq $'runner\tservice\tdaemon\texample.test.daemon' \
    "$state_home/resources/macos.tsv" || false
  grep -Fq $'runner\tscheduled-job\tmorning\texample.test.morning' \
    "$state_home/resources/macos.tsv" || false
  [ "$(grep -Fc 'apply-resource' "$RESOURCE_LOG")" -eq 1 ] || false
}

@test "apply target and scope compose by intersection" {
  write_resource_fixture
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RESOURCE_LOG="$RESOURCE_LOG" "$RIG" apply --target scheduled-job:morning --scope tools --dry-run
  [ "$status" -eq 0 ] || false
  ! rig_test_report_contains "$output" $'morning\tscheduled-job\trunner\tplanned' || false
  [ ! -s "$RESOURCE_LOG" ] || false
}

@test "narrow scope refuses a target whose missing prerequisite is excluded" {
  write_resource_fixture
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RESOURCE_LOG="$RESOURCE_LOG" "$RIG" apply --target service:daemon --scope resources
  [ "$status" -eq 2 ] || false
  [[ "$output" == *"target requires missing tool 'base' outside --scope resources"* ]] || false
  [ ! -s "$RESOURCE_LOG" ] || false
}

@test "port target names its observational boundary and selected owner" {
  write_port_fixture
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" apply --target port:required-api --dry-run
  [ "$status" -eq 0 ] || false
  [[ "$output" == *'Target port:required-api: observational-only; reconciling its owner'* ]] || false
  rig_test_report_contains "$output" $'alpha\t-\tskipped\tcatalogue-only\ttarget' || false
}

output_has_table_row() {
  local expected

  expected=$1
  printf '%s\n' "$output" | awk -v expected="$expected" '
    {
      gsub(/  +/, "\t")
      if ($0 == expected) {
        found = 1
      }
    }
    END { exit !found }
  '
}

write_minimal_config() {
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Essential tools"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "Test parsing"' \
    'rationale = "A dependable test tool"' \
    'platforms = ["any"]' \
    'install.provider = "homebrew"' \
    'install.kind = "formula"' \
    'install.locator = "alpha"' \
    'install.platforms = ["any"]' \
    '[profile.default]' \
    'tools = ["alpha"]' >"$CONFIG_HOME/rig.toml"
}

write_recording_provider() {
  ORCHESTRATION_LOG=$BATS_TEST_TMPDIR/provider-log-$BATS_TEST_NUMBER
  ORCHESTRATION_PROVIDER=$BATS_TEST_TMPDIR/provider-$BATS_TEST_NUMBER
  ORCHESTRATION_MARKER=$BATS_TEST_TMPDIR/provider-marker-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "BEGIN\\n" >>"$RIG_TEST_LOG"' \
    'for argument in "$@"; do printf "ARG=%s\\n" "$argument" >>"$RIG_TEST_LOG"; done' \
    'while [ "$#" -gt 0 ] && [ "$1" != rig-provider-v1 ]; do shift; done' \
    '[ "$#" -ge 6 ] || exit 64' \
    'verb=$2' \
    'tool=$4' \
    'locator=$6' \
    'printf "CALL=%s:%s:%s\\n" "$verb" "$tool" "$locator" >>"$RIG_TEST_LOG"' \
    'case "$verb:$locator" in' \
    '  observe:exit-7) exit 7 ;;' \
    '  observe:exit-126) exit 126 ;;' \
    '  observe:empty) exit 0 ;;' \
    '  observe:invalid-response) printf "%s\\n" surprise ;;' \
    '  observe:multiline) printf "%s\\n" present extra ;;' \
    '  observe:diagnostics) printf "%s\\n" observation-diagnostic >&2; printf "%s\\n" present ;;' \
    '  observe:*) printf "%s\\n" "$locator" ;;' \
    '  apply:fail) exit 7 ;;' \
    '  apply:exit-126) printf "%s\\n" provider-marker >&2; exit 126 ;;' \
    '  apply:diagnostics) printf "%s\\n" application-stdout; printf "%s\\n" application-stderr >&2; exit 0 ;;' \
    '  apply:*) exit 0 ;;' \
    '  *) exit 65 ;;' \
    'esac' >"$ORCHESTRATION_PROVIDER"
  chmod +x "$ORCHESTRATION_PROVIDER"
}

write_orchestration_config() {
  write_recording_provider
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Orchestration fixtures"' \
    '[tool.app]' \
    'name = "App"' \
    'category = "core"' \
    'purpose = "Exercise a dependent tool"' \
    'rationale = "It verifies dependency ordering"' \
    'platforms = ["any"]' \
    'requires = ["base"]' \
    'install.provider = "runner"' \
    'install.kind = "executable"' \
    'install.locator = "present"' \
    'install.arguments = ["install * value"]' \
    '[tool.base]' \
    'name = "Base"' \
    'category = "core"' \
    'purpose = "Exercise a prerequisite"' \
    'rationale = "It must run before app"' \
    'platforms = ["any"]' \
    'install.provider = "runner"' \
    'install.kind = "executable"' \
    'install.locator = "present"' \
    '[tool.independent]' \
    'name = "Independent"' \
    'category = "core"' \
    'purpose = "Exercise an independent branch"' \
    'rationale = "It still runs after another branch fails"' \
    'platforms = ["any"]' \
    'install.provider = "runner"' \
    'install.kind = "executable"' \
    'install.locator = "present"' \
    '[tool.notes]' \
    'name = "Notes"' \
    'category = "core"' \
    'purpose = "Exercise catalogue-only state"' \
    'rationale = "It is descriptive rather than materialised"' \
    'platforms = ["any"]' \
    '[profile.default]' \
    'tools = ["app", "independent", "notes"]' \
    '[provider.runner]' \
    'adapter = "custom"' \
    "executable = \"$ORCHESTRATION_PROVIDER\"" \
    "arguments = [\"provider value;\$(touch $ORCHESTRATION_MARKER)\"]" \
    'capabilities = ["observe", "apply"]' \
    >"$CONFIG_HOME/rig.toml"
}

write_named_profile_config() {
  write_orchestration_config
  printf '%s\n' '[profile.bootstrap]' 'tools = ["app"]' >>"$CONFIG_HOME/rig.toml"
}

write_port_fixture() {
  PORT_LSOF=$BATS_TEST_TMPDIR/lsof-$BATS_TEST_NUMBER
  PORT_LSOF_LOG=$BATS_TEST_TMPDIR/lsof-log-$BATS_TEST_NUMBER
  PORT_PS=$BATS_TEST_TMPDIR/ps-$BATS_TEST_NUMBER
  PORT_PS_LOG=$BATS_TEST_TMPDIR/ps-log-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$*" >>"$RIG_TEST_LSOF_LOG"' \
    'printf "%s" "${RIG_TEST_LSOF_OUTPUT:-}"' \
    'exit "${RIG_TEST_LSOF_EXIT:-0}"' >"$PORT_LSOF"
  chmod +x "$PORT_LSOF"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$*" >>"$RIG_TEST_PS_LOG"' \
    'printf "%s" "${RIG_TEST_PS_OUTPUT:-}"' \
    'exit "${RIG_TEST_PS_EXIT:-0}"' >"$PORT_PS"
  chmod +x "$PORT_PS"
  export RIG_PS_COMMAND=$PORT_PS
  export RIG_TEST_PS_LOG=$PORT_PS_LOG
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Port fixtures"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "Own fixture listeners"' \
    'rationale = "It gives listener observations a stable owner"' \
    'platforms = ["any"]' \
    'profiles = ["default", "public"]' \
    '[profile.default]' \
    'name = "Default"' \
    'purpose = "Private machine intent"' \
    '[profile.public]' \
    'name = "Public"' \
    'purpose = "Public catalogue view"' \
    'kind = "view"' \
    '[port.required-api]' \
    'name = "Required API"' \
    'purpose = "Keep the private API available"' \
    'rationale = "Local tools rely on its stable address"' \
    'protocol = "tcp"' \
    'port = 4101' \
    'scope = "loopback"' \
    'mode = "required"' \
    'owner = "tool:alpha"' \
    'profiles = ["default", "public"]' \
    '[port.on-demand-api]' \
    'name = "On-demand API"' \
    'purpose = "Reserve a private development endpoint"' \
    'rationale = "Projects can use one predictable local address"' \
    'protocol = "tcp"' \
    'port = 4102' \
    'scope = "loopback"' \
    'mode = "on-demand"' \
    'owner = "tool:alpha"' \
    'profiles = ["default"]' \
    '[port.allocated-api]' \
    'name = "Allocated API"' \
    'purpose = "Allocate a future private endpoint"' \
    'rationale = "The allocation prevents local planning collisions"' \
    'protocol = "tcp"' \
    'port = 4103' \
    'scope = "loopback"' \
    'mode = "allocated"' \
    'owner = "tool:alpha"' \
    'profiles = ["default"]' \
    '[port.free-allocation]' \
    'name = "Free allocation"' \
    'purpose = "Keep another endpoint available"' \
    'rationale = "Absence is healthy until its owner needs it"' \
    'protocol = "tcp"' \
    'port = 4104' \
    'scope = "all-interfaces"' \
    'mode = "allocated"' \
    'owner = "tool:alpha"' \
    'profiles = ["default"]' \
    '[provider.inspector]' \
    'adapter = "custom"' \
    "executable = \"$PORT_LSOF\"" \
    'capabilities = ["observe"]' >"$CONFIG_HOME/rig.toml"
}

run_loader() {
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    bash -c '. "$1"; rig_load_config' _ "$RIG"
}

@test "large catalogue queries preserve deterministic results without provider execution" {
  write_large_catalogue_fixture "$CONFIG_HOME/rig.toml"


  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --all --category category-1
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 22 ]
  [[ "${lines[2]}" == tool-005* ]] || false
  [[ "${lines[21]}" == tool-100* ]] || false
  rig_test_report_contains "$output" $'tool-005\tTool 005\tcategory-1\tExercise deterministic catalogue query 005\ntool-100\tTool 100\tcategory-1\tExercise deterministic catalogue query 100' || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 0 ]
  [[ "$output" == $'Profile:  default\nPlatform: macos\nTools:    100\n\nID'* ]] || false
  [[ "$output" == *'tool-100'*'Tool 100'*'category-1'*'Exercise deterministic catalogue query 100'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show tool-100
  [ "$status" -eq 0 ]
  [[ "$output" == *"Requires: tool-099"* ]] || false
  [[ "$output" == *"Profiles: default (inherited), developer (direct)"* ]] || false
  [[ "$output" == *"Installation: fixture (formula: fixture/tool-100)"* ]] || false
}

@test "sourceable model indexes every large catalogue field within its section span" {
  write_large_catalogue_fixture "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    section_index=0
    field_total=0
    while [ "$section_index" -lt "${#RIG_SECTION_NAMES[@]}" ]; do
      field_index=${RIG_SECTION_FIELD_STARTS[$section_index]}
      field_end=${RIG_SECTION_FIELD_ENDS[$section_index]}
      while [ "$field_index" -lt "$field_end" ]; do
        [ "${RIG_FIELD_SECTIONS[$field_index]}" -eq "$section_index" ] || exit 3
        field_total=$((field_total + 1))
        field_index=$((field_index + 1))
      done
      section_index=$((section_index + 1))
    done
    rig_section_index tool.tool-100 || exit
    printf "sections=%s fields=%s lookup=%s\n" \
      "${#RIG_SECTION_NAMES[@]}" "$field_total" "${RIG_SECTION_NAMES[$RIG_INDEX]}"
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = "sections=210 fields=1615 lookup=tool.tool-100" ]
}

write_query_config() {
  QUERY_MARKER=$BATS_TEST_TMPDIR/provider-invoked-$BATS_TEST_NUMBER
  QUERY_PROVIDER=$BATS_TEST_TMPDIR/provider-$BATS_TEST_NUMBER
  printf '#!/usr/bin/env bash\nprintf invoked >"%s"\n' "$QUERY_MARKER" >"$QUERY_PROVIDER"
  chmod +x "$QUERY_PROVIDER"

  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.foundation]' \
    'name = "Foundation"' \
    'purpose = "Core command-line foundations"' \
    '[category.navigation]' \
    'name = "Navigation"' \
    'purpose = "Move through Knowledge Islands"' \
    '[profile.minimal]' \
    'tools = ["git"]' \
    '[profile.knowledge-islands]' \
    'profiles = ["minimal"]' \
    'tools = ["mgit"]' \
    '[profile.focused]' \
    'tools = ["mgit"]' \
    '[profile.default]' \
    'profiles = ["knowledge-islands"]' \
    'tools = ["fzf"]' \
    '[provider.marker]' \
    'adapter = "custom"' \
    'capabilities = ["observe"]' \
    "executable = \"$QUERY_PROVIDER\"" >"$CONFIG_HOME/rig.toml"

  printf '%s\n' \
    '[tool.lazygit]' \
    'name = "LazyGit"' \
    'category = "navigation"' \
    'purpose = "Browse Git interactively"' \
    'rationale = "It is a visual alternative"' \
    'platforms = ["any"]' >"$CONFIG_HOME/conf.d/10-lazygit.toml"
  printf '%s\n' \
    '[tool.git]' \
    'name = "Git"' \
    'category = "foundation"' \
    'purpose = "Track source history"' \
    'rationale = "Other navigation tools depend on it"' \
    'platforms = ["any"]' >"$CONFIG_HOME/conf.d/20-git.toml"
  printf '%s\n' \
    '[tool.mgit]' \
    'name = "MGit"' \
    'category = "navigation"' \
    'purpose = "Navigate many repositories"' \
    'rationale = "It presents the Knowledge Islands estate"' \
    'platforms = ["macos", "linux"]' \
    'requires = ["git"]' \
    'related = ["fzf"]' \
    'alternatives = ["lazygit"]' \
    'install.provider = "marker"' \
    'install.kind = "executable"' \
    'install.locator = "mgit"' \
    'install.platforms = ["macos"]' >"$CONFIG_HOME/conf.d/30-mgit.toml"
  printf '%s\n' \
    '[tool.fzf]' \
    'name = "fzf"' \
    'category = "navigation"' \
    'purpose = "Select entries quickly"' \
    'rationale = "It makes navigation concise"' \
    'platforms = ["any"]' >"$CONFIG_HOME/conf.d/40-fzf.toml"
}

@test "help describes the current command surface" {
  run "$RIG" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Describe and manage a person's working setup."* ]] || false
  for command in init repair show status capture apply remove upgrade doctor diag export help completion; do
    [[ "$output" == *"  $command"* ]] || false
  done
  for command in list explain bootstrap update maintain run paths; do
    [[ "$output" != *"  $command "* ]] || false
  done
  [[ "$output" == *'Describe the selected setup or one declared item.'* ]] || false
}

@test "diag is share-safe by default and help resolves command topics" {
  run env RIG_CONFIG_HOME="$CONFIG_HOME" "$RIG" diag
  [ "$status" -eq 0 ] || false
  [[ "$output" == *'Configuration: '* ]] || false
  [[ "$output" != *"$CONFIG_HOME"* ]] || false

  run env RIG_CONFIG_HOME="$CONFIG_HOME" "$RIG" diag --full
  [ "$status" -eq 0 ] || false
  [[ "$output" == *"Config home: $CONFIG_HOME"* ]] || false

  run "$RIG" help diag
  [ "$status" -eq 0 ] || false
  [[ "$output" == *'Usage: rig diag'* ]] || false
  run "$RIG" help help
  [ "$status" -eq 0 ] || false
  [[ "$output" == *'Commands:'* ]] || false
  run "$RIG" help nonexistent
  [ "$status" -eq 2 ] || false
}

@test "command help explains history and the unattended boundary" {
  for command in status doctor; do
    run "$RIG" "$command" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *'historical apply failures separately from current observations'* ]] || false
  done
  run "$RIG" apply --help
  [ "$status" -eq 0 ]
  [[ "$output" == *'later success clears the matching historical failure'* ]] || false
  run "$RIG" upgrade --help
  [ "$status" -eq 0 ]
  [[ "$output" == *'Give native stdin EOF, skip App Store upgrades, and record outcomes.'* ]] || false
  [[ "$output" == *'Homebrew NONINTERACTIVE=1'* ]] || false
  [[ "$output" == *'does not prevent terminal or graphical authentication or impose a time limit'* ]] || false
}

@test "public command inventory stays aligned across documentation" {
  repo_root=$BATS_TEST_DIRNAME/..
  bash_completion=$("$RIG" completion bash)
  zsh_completion=$("$RIG" completion zsh)
  for command in init repair show status capture apply remove upgrade doctor diag export help completion; do
    grep -Fq "\`rig $command" "$repo_root/docs/guides/user/commands.md"
    grep -Fq "rig $command" "$repo_root/man/rig.1"
    [[ "$bash_completion" == *" $command"* ]] || false
    [[ "$zsh_completion" == *"$command:"* ]] || false
  done
  grep -Fq '[Get started with Rig](docs/guides/user/getting-started.md)' "$repo_root/README.md"
  grep -Fq 'man rig' "$repo_root/README.md"
}

@test "completion and help provide command-local help" {
  for flag in -h --help; do
    run "$RIG" completion "$flag"

    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: rig completion bash|zsh"* ]] || false

    run "$RIG" help "$flag"

    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: rig [options] [command]"* ]] || false
  done
}

@test "release surfaces distinguish unpublished candidate from latest immutable release" {
  repo_root=$BATS_TEST_DIRNAME/..

  grep -Fxq 'RIG_VERSION=0.9.1+dev' "$repo_root/src/rig/00-runtime.bash"
  grep -Fxq 'RIG_VERSION=0.9.1+dev' "$repo_root/bin/rig"
  grep -Fxq '## Pre-1.0 baseline' "$repo_root/CHANGELOG.md"
  grep -Fxq -- '- `rig upgrade`' "$repo_root/CHANGELOG.md"
  ! grep -Eq '^## \[[0-9]+\.' "$repo_root/CHANGELOG.md" || false
  grep -Fq 'v0.9.1/install.sh' "$repo_root/README.md"
  grep -Fq 'rig 0.9.1+dev' "$repo_root/README.md"
  grep -Fq 'v0.9.1/install.sh' "$repo_root/docs/guides/user/getting-started.md"
  grep -Fq 'reports `rig 0.9.1`' "$repo_root/docs/guides/user/getting-started.md"
  grep -Fq 'v0.9.1/install.sh' "$repo_root/man/rig.1"
  grep -Fq 'latest immutable release is `v0.9.1`' "$repo_root/README.md"
  grep -Fq 'latest immutable release, currently `v0.9.1`' "$repo_root/docs/guides/user/getting-started.md"
  grep -Fq 'latest immutable release, currently v0.9.1' "$repo_root/man/rig.1"
  ! grep -Fq 'unpublished' "$repo_root/README.md" || false
  ! grep -Fq 'unpublished' "$repo_root/docs/guides/user/getting-started.md" || false
  ! grep -Fq 'unpublished' "$repo_root/man/rig.1" || false
  grep -Fq 'linked executable reports rig 0.9.1+dev' "$repo_root/man/rig.1"
  grep -Fq "grep -Eq '^[0-9]+\\.[0-9]+\\.[0-9]+$'" "$repo_root/.github/workflows/ci.yml"
}

@test "version comes from the executable marker" {
  run "$RIG" --version

  [ "$status" -eq 0 ]
  [ "$output" = "rig 0.9.1+dev" ]
}

@test "doctor verbose reports stable runtime, default paths, and missing configuration" {
  run env \
    HOME="$TEST_HOME" \
    RIG_CONFIG_HOME= RIG_DATA_HOME= RIG_STATE_HOME= RIG_CACHE_HOME= \
    XDG_CONFIG_HOME= XDG_DATA_HOME= XDG_STATE_HOME= XDG_CACHE_HOME= \
    RIG_PLATFORM=macos \
    "$RIG" doctor --verbose

  [ "$status" -eq 1 ]
  [[ "$output" == *"$(printf 'Runtime:\n  Rig version: 0.9.1+dev\n  Executable: %s\n  Bash version: %s\n  Selected platform: macos\nPaths:\n  Config home: %s/.config/rig\n  Data home: %s/.local/share/rig\n  State home: %s/.local/state/rig\n  Cache home: %s/.cache/rig\nConfiguration:\n  Root config: %s/.config/rig/rig.toml (absent)\n  Fragment count: 0\n  Status: missing' "$RIG" "$BASH_VERSION" "$TEST_HOME" "$TEST_HOME" "$TEST_HOME" "$TEST_HOME" "$TEST_HOME")" ]] || false
}

@test "doctor verbose follows XDG base directories" {
  run env \
    HOME=/tmp/rig-home \
    XDG_CONFIG_HOME=/tmp/rig-config \
    XDG_DATA_HOME=/tmp/rig-data \
    XDG_STATE_HOME=/tmp/rig-state \
    XDG_CACHE_HOME=/tmp/rig-cache \
    "$RIG" doctor --verbose

  [ "$status" -eq 1 ]
  [[ "$output" == *"  Config home: /tmp/rig-config/rig"* ]] || false
  [[ "$output" == *"  Data home: /tmp/rig-data/rig"* ]] || false
  [[ "$output" == *"  State home: /tmp/rig-state/rig"* ]] || false
  [[ "$output" == *"  Cache home: /tmp/rig-cache/rig"* ]] || false
  [[ "$output" == *"  Root config: /tmp/rig-config/rig/rig.toml"* ]] || false
}

@test "Rig diagnostic path overrides take precedence" {
  run env \
    HOME=/tmp/rig-home \
    RIG_CONFIG_HOME=/tmp/custom-config \
    RIG_DATA_HOME=/tmp/custom-data \
    RIG_STATE_HOME=/tmp/custom-state \
    RIG_CACHE_HOME=/tmp/custom-cache \
    "$RIG" doctor --verbose

  [ "$status" -eq 1 ]
  [[ "$output" == *"  Config home: /tmp/custom-config"* ]] || false
  [[ "$output" == *"  Data home: /tmp/custom-data"* ]] || false
  [[ "$output" == *"  State home: /tmp/custom-state"* ]] || false
  [[ "$output" == *"  Cache home: /tmp/custom-cache"* ]] || false
  [[ "$output" == *"  Root config: /tmp/custom-config/rig.toml"* ]] || false
}

@test "completion emits shell registration" {
  run "$RIG" completion bash
  [ "$status" -eq 0 ]
  [[ "$output" == *'complete -F _rig rig'* ]] || false
  [[ "$output" == *'init repair show status capture apply remove upgrade doctor diag export help completion'* ]] || false
  [[ "$output" == *'--all --category --format'* ]] || false
  [[ "$output" == *'--verbose'* ]] || false
  for command in list explain bootstrap update maintain run; do
    [[ "$output" != *"    $command)"* ]] || false
  done
  run "$RIG" completion zsh
  [ "$status" -eq 0 ]
  [[ "$output" == *'#compdef rig'* ]] || false
  [[ "$output" == *'upgrade:upgrade selected provider-managed tools and skills'* ]] || false
  [[ "$output" == *"*:installed item:"* ]] || false
}

@test "all accepted command options are described and completed" {
  bash_completion=$("$RIG" completion bash)
  zsh_completion=$("$RIG" completion zsh)
  for command in init show status capture apply upgrade doctor export completion; do
    case "$command" in
      init) expected='--dry-run' ;;
      show) expected='--profile --all --category --format' ;;
      status) expected='--profile --problems --unmanaged --retired --format' ;;
      capture) expected='--provider --profile --dry-run --output --category --purpose --rationale' ;;
      apply) expected='--profile --scope --target --dry-run --format' ;;
      upgrade) expected='--profile --dry-run --unattended --format' ;;
      doctor) expected='--profile --verbose --format' ;;
      export) expected='--profile --output --title --base-url' ;;
      completion) expected= ;;
    esac
    run "$RIG" "$command" --help
    [ "$status" -eq 0 ]
    for option in $expected; do
      [[ "$output" == *"$option"* ]] || false
      [[ "$bash_completion" == *"$command)"*"$option"* ]] || false
      [[ "$zsh_completion" == *"$command)"*"$option"* ]] || false
    done
  done
}

@test "completion definitions evaluate and expose accepted options" {
  run bash -c '
    eval "$("$1" completion bash)"
    COMP_CWORD=2
    for command in init show status capture apply upgrade doctor export; do
      COMP_WORDS=(rig "$command" --)
      COMPREPLY=()
      _rig
      printf "%s:%s\n" "$command" "${COMPREPLY[*]}"
    done
  ' _ "$RIG"
  [ "$status" -eq 0 ]
  [[ "$output" == *'show:--help --profile --all --category --format'* ]] || false
  [[ "$output" == *'doctor:--help --profile --unmanaged --verbose --format'* ]] || false
  [[ "$output" == *'capture:--help --provider --profile --dry-run --output --category --purpose --rationale'* ]] || false
  run zsh -f -c 'eval "$("$1" completion zsh)"; (( $+functions[_rig] ))' _ "$RIG"
  [ "$status" -eq 0 ]
}

@test "doctor verbose reports valid configuration metadata and fragment count" {
  write_minimal_config
  sed '/^install\./d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/catalogue.toml"
  mv "$CONFIG_HOME/catalogue.toml" "$CONFIG_HOME/rig.toml"
  printf '%s\n' '# first fragment' >"$CONFIG_HOME/conf.d/10-first.toml"
  printf '%s\n' '# second fragment' >"$CONFIG_HOME/conf.d/20-second.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    XDG_DATA_HOME= XDG_STATE_HOME= XDG_CACHE_HOME= RIG_PLATFORM=macos "$RIG" doctor --verbose

  [ "$status" -eq 0 ]
  [[ "$output" == *"$(printf 'Runtime:\n  Rig version: 0.9.1+dev\n  Executable: %s\n  Bash version: %s\n  Selected platform: macos\nPaths:\n  Config home: %s\n  Data home: %s/.local/share/rig\n  State home: %s/.local/state/rig\n  Cache home: %s/.cache/rig\nConfiguration:\n  Root config: %s/rig.toml\n  Fragment count: 2\n  Status: valid\n  Default profile: default\n  Selection mode: central\n  Profiles: 1\n  Tools: 1\n  Skills: 0\n  Managed resources: 0\n  Ports: 0\n  Tool variants: 0' "$RIG" "$BASH_VERSION" "$CONFIG_HOME" "$TEST_HOME" "$TEST_HOME" "$TEST_HOME" "$CONFIG_HOME")" ]] || false
}

@test "doctor verbose accepts fragment-only configuration and reports the optional root absent" {
  write_minimal_config
  sed '/^install\./d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/catalogue.toml"
  mv "$CONFIG_HOME/catalogue.toml" "$CONFIG_HOME/rig.toml"
  mv "$CONFIG_HOME/rig.toml" "$CONFIG_HOME/conf.d/20-complete.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" doctor --verbose

  [ "$status" -eq 0 ]
  [[ "$output" == *"  Root config: $CONFIG_HOME/rig.toml (absent)"* ]] || false
  [[ "$output" == *"  Fragment count: 1"* ]] || false
  [[ "$output" == *"  Status: valid"* ]] || false
  [[ "$output" != *"  Schema:"* ]] || false
}

@test "doctor verbose summarizes invalid configuration without parser diagnostics" {
  printf '%s\n' '[rig]' 'schema = 2' 'default-profile = "default"' >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" doctor --verbose

  [ "$status" -eq 1 ]
  [[ "$output" == *"  Status: invalid"* ]] || false
  [[ "$output" != *"  Schema:"* ]] || false
  [[ "$output" != *"  Default profile:"* ]] || false
  [[ "$output" != *"rig: error:"* ]] || false
}

@test "show validates configuration without invoking providers" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show

  [ "$status" -eq 0 ]
  [[ "$output" == *"Profile:  default"* ]] || false
  [ ! -e "$QUERY_MARKER" ]
}

@test "doctor verbose reports the invoked linked executable path" {
  write_minimal_config
  sed '/^install\./d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/catalogue.toml"
  mv "$CONFIG_HOME/catalogue.toml" "$CONFIG_HOME/rig.toml"
  link_dir=$BATS_TEST_TMPDIR/linked-bin-$BATS_TEST_NUMBER
  mkdir -p "$link_dir"
  ln -s "$RIG" "$link_dir/rig"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$link_dir/rig" doctor --verbose

  [ "$status" -eq 0 ]
  [[ "$output" == *"  Executable: $link_dir/rig"* ]] || false
}

@test "doctor verbose help is local and unknown commands show current usage" {
  missing_config=$BATS_TEST_TMPDIR/missing-config-$BATS_TEST_NUMBER
  run env RIG_CONFIG_HOME="$missing_config" "$RIG" doctor --verbose --help

  [ "$status" -eq 0 ]
  [[ "$output" == *'Usage: rig doctor'* ]] || false

  error_file=$BATS_TEST_TMPDIR/unknown-error-$BATS_TEST_NUMBER
  run bash -c 'error_file=$1; shift; "$@" 2>"$error_file"' _ "$error_file" \
    env RIG_CONFIG_HOME="$missing_config" "$RIG" unknown
  [ "$status" -eq 2 ] || false
  [ -z "$output" ] || false
  unknown_error=$(cat "$error_file")

  for command in list explain bootstrap update maintain run publish clean paths; do
    for form in command command-help help-topic; do
      case "$form" in
        command) set -- "$command" ;;
        command-help) set -- "$command" --help ;;
        help-topic) set -- help "$command" ;;
      esac
      run bash -c 'error_file=$1; shift; "$@" 2>"$error_file"' _ "$error_file" \
        env RIG_CONFIG_HOME="$missing_config" "$RIG" "$@"

      [ "$status" -eq 2 ] || false
      [ -z "$output" ] || false
      [ "$(cat "$error_file")" = "${unknown_error/unknown command: unknown/unknown command: $command}" ] || false
    done
  done
}

@test "show describes default and named resolved profiles deterministically" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" OSTYPE=unrecognised RIG_PLATFORM=macos \
    "$RIG" show
  [ "$status" -eq 0 ]
  [ "$output" = $'Profile:  default\nPlatform: macos\nTools:    3\n\nID    NAME  CATEGORY    PURPOSE\n----  ----  ----------  --------------------------\nfzf   fzf   navigation  Select entries quickly\ngit   Git   foundation  Track source history\nmgit  MGit  navigation  Navigate many repositories\n\nSkills: 0' ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --profile minimal
  [ "$status" -eq 0 ]
  [ "$output" = $'Profile:  minimal\nPlatform: macos\nTools:    1\n\nID   NAME  CATEGORY    PURPOSE\n---  ----  ----------  --------------------\ngit  Git   foundation  Track source history\n\nSkills: 0' ]
}

@test "show bounds wide table rows and wraps complete prose" {
  write_minimal_config
  long_purpose='Summarise a deliberately long purpose that would otherwise force the profile table beyond its stable terminal width and make the selected rig difficult to scan quickly'
  sed "s|purpose = \"Test parsing\"|purpose = \"$long_purpose\"|" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/wide.toml"
  mv "$CONFIG_HOME/wide.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show

  [ "$status" -eq 0 ]
  [ "${#lines[5]}" -le 120 ]
  [[ "$output" != *...* ]] || false
  [[ "$output" == *'scan quickly'* ]] || false
  printf '%s\n' "$output" | awk 'length > 120 { exit 1 }'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --format json
  [ "$status" -eq 0 ]
  [[ "$output" == *"$long_purpose"* ]] || false
}

@test "report tables preserve long catalogue identifiers" {
  write_minimal_config
  local long_id
  long_id=tool-with-an-identifier-longer-than-the-old-column-limit
  sed "s/alpha/$long_id/g" "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/long.toml"
  mv "$CONFIG_HOME/long.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show
  [ "$status" -eq 0 ]
  [[ "$output" == *"$long_id  Alpha"* ]] || false
  [[ "$output" != *"tool-with-an-identifier..."* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status
  [ "$status" -eq 1 ]
  [[ "$output" == *"$long_id  homebrew"* ]] || false
}

@test "show and mutation commands emit parseable JSON projections" {
  write_orchestration_config
  for command in show apply upgrade; do
    case "$command" in
      show) set -- show --format json ;;
      *) set -- "$command" --dry-run --format json ;;
    esac
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" "$@"
    [ "$status" -eq 0 ]
    printf '%s\n' "$output" | /usr/bin/python3 -m json.tool >/dev/null || false
    [[ "$output" == *'"command":"'"$command"'"'* ]] || false
  done
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show --all --format json
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["command"] == "show" and len(d["tools"]) == 4' || false
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show app --format json
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["platform"] == "macos" and d["target"] == "app"' || false
}

@test "new report formats reject invalid values before provider dispatch" {
  write_orchestration_config
  for command in show apply upgrade doctor capture; do
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" "$command" --format yaml
    [ "$status" -eq 2 ]
    [[ "$output" == *"usage: rig $command"* ]] || false
  done
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "catalogue JSON retains multiline prose while tables stay on one line" {
  write_minimal_config
  sed 's|purpose = "Test parsing"|purpose = "Line one\\nLine two"|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/multiline.toml"
  mv "$CONFIG_HOME/multiline.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --all
  [ "$status" -eq 0 ]
  [[ "$output" == *'Line one\nLine two'* ]] || false
  [ "${#lines[@]}" -eq 3 ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --all --format json
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); assert d["tools"][0]["purpose"] == "Line one\nLine two"' || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show alpha --format json
  [ "$status" -eq 0 ]
  printf '%s\n' "$output" | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); assert next(x["value"] for x in d["fields"] if x["label"] == "Purpose") == "Line one\nLine two"' || false
}

@test "provider diagnostics finish before the buffered apply table begins" {
  local line line_number last_diagnostic header_line
  write_orchestration_config
  sed 's/install.locator = "present"/install.locator = "diagnostics"/g' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/diagnostics.toml"
  mv "$CONFIG_HOME/diagnostics.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PROGRESS=never RIG_OUTCOME=never RIG_TEST_LOG="$ORCHESTRATION_LOG" \
    "$RIG" apply
  [ "$status" -eq 0 ]
  last_diagnostic=0
  header_line=0
  line_number=0
  while IFS= read -r line; do
    line_number=$((line_number + 1))
    case "$line" in
      application-stderr) last_diagnostic=$line_number ;;
      TOOL*PROVIDER*RESULT*) header_line=$line_number ;;
    esac
  done <<< "$output"
  [ "$last_diagnostic" -gt 0 ]
  [ "$header_line" -gt "$last_diagnostic" ]
  rig_test_report_contains "$output" $'base\trunner\tcompleted\t-' || false
}

@test "queries reject an unknown detected platform unless explicitly overridden" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" OSTYPE=unrecognised RIG_PLATFORM= \
    "$RIG" show

  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: unsupported platform 'unrecognised'"* ]] || false
}

@test "show catalogue narrows stable catalogue output by category and resolved profile" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --all
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 6 ]
  rig_test_report_contains "$output" $'ID\tNAME\tCATEGORY\tPURPOSE\nfzf\tfzf\tnavigation\tSelect entries quickly\ngit\tGit\tfoundation\tTrack source history\nlazygit\tLazyGit\tnavigation\tBrowse Git interactively\nmgit\tMGit\tnavigation\tNavigate many repositories' || false
  expected=$output

  mv "$CONFIG_HOME/conf.d/10-lazygit.toml" "$CONFIG_HOME/conf.d/swap.toml"
  mv "$CONFIG_HOME/conf.d/40-fzf.toml" "$CONFIG_HOME/conf.d/10-lazygit.toml"
  mv "$CONFIG_HOME/conf.d/swap.toml" "$CONFIG_HOME/conf.d/40-fzf.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --all
  [ "$status" -eq 0 ]
  [ "$output" = "$expected" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --all --category navigation
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 5 ]
  rig_test_report_contains "$output" $'fzf\tfzf\tnavigation\tSelect entries quickly\nlazygit\tLazyGit\tnavigation\tBrowse Git interactively\nmgit\tMGit\tnavigation\tNavigate many repositories' || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --profile knowledge-islands
  [ "$status" -eq 0 ]
  [[ "$output" == *"Tools:    2"* ]] || false
  rig_test_report_contains "$output" $'git\tGit\tfoundation\tTrack source history\nmgit\tMGit\tnavigation\tNavigate many repositories' || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show --profile knowledge-islands --category navigation
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  rig_test_report_contains "$output" $'mgit\tMGit\tnavigation\tNavigate many repositories' || false
}

@test "show item reports declared and derived tool metadata" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show mgit

  [ "$status" -eq 0 ]
  [ "$output" = $'Tool: mgit\nName: MGit\nCategory: navigation (Navigation)\nPurpose: Navigate many repositories\nRationale: It presents the Knowledge Islands estate\nPlatforms: linux, macos\nRequires: git (Git)\nRelated: fzf (fzf)\nAlternatives: lazygit (LazyGit)\nProfiles: default (inherited), focused (direct), knowledge-islands (direct)\nConfigured by: none\nInstallation: marker (executable: mgit)\nArtifacts: none' ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show git
  [ "$status" -eq 0 ]
  [[ "$output" == *"Profiles: default (inherited), focused (required), knowledge-islands (inherited), minimal (direct)"* ]] || false
  [[ "$output" == *'Related: none'* ]] || false
  [[ "$output" == *'Alternatives: none'* ]] || false
}

@test "show item preserves punctuation in relationship display names" {
  write_query_config
  sed 's/name = "LazyGit"/name = "LazyGit: ready!"/' \
    "$CONFIG_HOME/conf.d/10-lazygit.toml" >"$CONFIG_HOME/conf.d/10-lazygit.next"
  mv "$CONFIG_HOME/conf.d/10-lazygit.next" "$CONFIG_HOME/conf.d/10-lazygit.toml"
  sed 's/related = \["fzf"\]/related = ["fzf", "git"]/' \
    "$CONFIG_HOME/conf.d/30-mgit.toml" >"$CONFIG_HOME/conf.d/30-mgit.next"
  mv "$CONFIG_HOME/conf.d/30-mgit.next" "$CONFIG_HOME/conf.d/30-mgit.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show mgit
  [ "$status" -eq 0 ] || false
  [[ "$output" == *'Related: fzf (fzf), git (Git)'* ]] || false
  [[ "$output" == *'Alternatives: lazygit (LazyGit: ready!)'* ]] || false
}

@test "source configuration rejects former binding tables before writing stdout" {
  write_query_config
  printf '%s\n' \
    '[provider.second]' \
    'adapter = "homebrew"' \
    '[binding.mgit.second]' \
    'kind = "formula"' \
    'locator = "other-mgit"' \
    'platforms = ["macos"]' >>"$CONFIG_HOME/rig.toml"

  error_file=$BATS_TEST_TMPDIR/explain-error-$BATS_TEST_NUMBER
  run bash -c 'error_file=$1; shift; "$@" 2>"$error_file"' _ "$error_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show mgit

  [ "$status" -eq 2 ]
  [ "$output" = "" ]
  error_output=$(<"$error_file")
  [[ "$error_output" == *"invalid section identity [binding.mgit.second]"* ]] || false
}

@test "catalogue queries never invoke a configured provider" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 0 ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show --profile default
  [ "$status" -eq 0 ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show mgit
  [ "$status" -eq 0 ]
  [ ! -e "$QUERY_MARKER" ]
}

@test "catalogue queries reject unknown identities with status two" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show --all --category absent
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: unknown category 'absent'"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show --profile absent
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: unknown profile 'absent'"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show absent
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: unknown tool 'absent'"* ]] || false
  [ ! -e "$QUERY_MARKER" ]
}

@test "catalogue query syntax is strict and exits two" {
  write_query_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" "$RIG" show --profile
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: usage: rig show [ITEM]"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" "$RIG" show --all --category navigation --category foundation
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: usage: rig show [ITEM]"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" "$RIG" show mgit extra
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: usage: rig show [ITEM]"* ]] || false

  missing_config=$BATS_TEST_TMPDIR/missing-config-$BATS_TEST_NUMBER
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" show --profile ""
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: usage: rig show [ITEM]"* ]] || false
  [[ "$output" != *"cannot read configuration file"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" show --all --category ""
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: usage: rig show [ITEM]"* ]] || false
  [[ "$output" != *"cannot read configuration file"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" show --profile ""
  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: usage: rig show [ITEM]"* ]] || false
  [[ "$output" != *"cannot read configuration file"* ]] || false
}

@test "catalogue commands provide local help without loading configuration" {
  missing_config=$BATS_TEST_TMPDIR/missing-help-config-$BATS_TEST_NUMBER

  for flag in -h --help; do
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" show "$flag"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: rig show [ITEM]"* ]] || false

    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" show --all "$flag"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: rig show [ITEM]"* ]] || false

    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" show "$flag"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Usage: rig show [ITEM]"* ]] || false
  done
}

@test "installer links into overridden executable and manual directories" {
  install_bin=$BATS_TEST_TMPDIR/bin
  install_man=$BATS_TEST_TMPDIR/man/man1

  run env \
    RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man \
    "$BATS_TEST_DIRNAME/../install.sh" --link

  [ "$status" -eq 0 ]
  [ -L "$install_bin/rig" ]
  [ -L "$install_man/rig.1" ]

  run "$install_bin/rig" --version

  [ "$status" -eq 0 ]
  [ "$output" = "rig 0.9.1+dev" ]
}

@test "release installer validates both artifacts before installing either" {
  fake_bin=$BATS_TEST_TMPDIR/installer-bin-$BATS_TEST_NUMBER
  install_bin=$BATS_TEST_TMPDIR/installed-bin-$BATS_TEST_NUMBER
  install_man=$BATS_TEST_TMPDIR/installed-man-$BATS_TEST_NUMBER
  downloaded_bin=$BATS_TEST_TMPDIR/downloaded-rig-$BATS_TEST_NUMBER
  downloaded_man=$BATS_TEST_TMPDIR/downloaded-rig-man-$BATS_TEST_NUMBER
  mkdir -p "$fake_bin" "$install_bin" "$install_man"
  printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\n" downloaded-rig' >"$downloaded_bin"
  printf '%s\n' 'not a Rig manual' >"$downloaded_man"
  printf '%s\n' old-rig >"$install_bin/rig"
  printf '%s\n' old-man >"$install_man/rig.1"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'case "$2" in' \
    '  */bin/rig) cp "$RIG_TEST_DOWNLOAD_BIN" "$4" ;;' \
    '  */man/rig.1)' \
    '    [ "${RIG_TEST_MANUAL_MODE:-fail}" = fail ] && exit 22' \
    '    cp "$RIG_TEST_DOWNLOAD_MAN" "$4"' \
    '    ;;' \
    '  *) exit 64 ;;' \
    'esac' >"$fake_bin/curl"
  chmod +x "$fake_bin/curl"

  run env \
    PATH="$fake_bin:$PATH" \
    RIG_VERSION=v0.1.0 \
    RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man \
    RIG_TEST_DOWNLOAD_BIN=$downloaded_bin \
    RIG_TEST_DOWNLOAD_MAN=$downloaded_man \
    "$BATS_TEST_DIRNAME/../install.sh"

  [ "$status" -eq 1 ]
  [[ "$output" == *"download failed: "*"/man/rig.1"* ]] || false
  [ "$(cat "$install_bin/rig")" = old-rig ]
  [ "$(cat "$install_man/rig.1")" = old-man ]

  run env \
    PATH="$fake_bin:$PATH" \
    RIG_VERSION=v0.1.0 \
    RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man \
    RIG_TEST_DOWNLOAD_BIN=$downloaded_bin \
    RIG_TEST_DOWNLOAD_MAN=$downloaded_man \
    RIG_TEST_MANUAL_MODE=invalid \
    "$BATS_TEST_DIRNAME/../install.sh"

  [ "$status" -eq 1 ]
  [[ "$output" == *"downloaded file is not the Rig manual"* ]] || false
  [ "$(cat "$install_bin/rig")" = old-rig ]
  [ "$(cat "$install_man/rig.1")" = old-man ]

  printf '%s\n' '.TH RIG 1 "test" "Rig" "User Commands"' >"$downloaded_man"
  run env \
    PATH="$fake_bin:$PATH" \
    RIG_VERSION=v0.1.0 \
    RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man \
    RIG_TEST_DOWNLOAD_BIN=$downloaded_bin \
    RIG_TEST_DOWNLOAD_MAN=$downloaded_man \
    RIG_TEST_MANUAL_MODE=valid \
    "$BATS_TEST_DIRNAME/../install.sh"

  [ "$status" -eq 0 ]
  cmp "$downloaded_bin" "$install_bin/rig"
  cmp "$downloaded_man" "$install_man/rig.1"
  [ -x "$install_bin/rig" ]
}

@test "release installer positional version takes precedence over environment" {
  fake_bin=$BATS_TEST_TMPDIR/pinned-installer-bin-$BATS_TEST_NUMBER
  install_bin=$BATS_TEST_TMPDIR/pinned-installed-bin-$BATS_TEST_NUMBER
  install_man=$BATS_TEST_TMPDIR/pinned-installed-man-$BATS_TEST_NUMBER
  curl_log=$BATS_TEST_TMPDIR/pinned-curl-log-$BATS_TEST_NUMBER
  mkdir -p "$fake_bin"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$2" >>"$RIG_TEST_CURL_LOG"' \
    'case "$2" in' \
    '  */bin/rig) printf "%s\n" "#!/usr/bin/env bash" "exit 0" >"$4" ;;' \
    '  */man/rig.1) printf "%s\n" ".TH RIG 1 \"test\" \"Rig\" \"User Commands\"" >"$4" ;;' \
    '  *) exit 70 ;;' \
    'esac' >"$fake_bin/curl"
  chmod +x "$fake_bin/curl"

  run env \
    PATH="$fake_bin:$PATH" \
    RIG_VERSION=v9.9.9 \
    RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man \
    RIG_TEST_CURL_LOG=$curl_log \
    "$BATS_TEST_DIRNAME/../install.sh" v0.1.0

  [ "$status" -eq 0 ]
  [ "$(sed -n '1p' "$curl_log")" = \
    "https://raw.githubusercontent.com/knowledgeislands/tools-rig/v0.1.0/bin/rig" ]
  [ "$(sed -n '2p' "$curl_log")" = \
    "https://raw.githubusercontent.com/knowledgeislands/tools-rig/v0.1.0/man/rig.1" ]
  [ "$(wc -l <"$curl_log" | tr -d ' ')" -eq 2 ]
}

@test "release installer unpinned invocation discovers the latest exact release" {
  fake_bin=$BATS_TEST_TMPDIR/latest-installer-bin-$BATS_TEST_NUMBER
  install_bin=$BATS_TEST_TMPDIR/latest-installed-bin-$BATS_TEST_NUMBER
  install_man=$BATS_TEST_TMPDIR/latest-installed-man-$BATS_TEST_NUMBER
  curl_log=$BATS_TEST_TMPDIR/latest-curl-log-$BATS_TEST_NUMBER
  mkdir -p "$fake_bin"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$2" >>"$RIG_TEST_CURL_LOG"' \
    'case "$2" in' \
    '  https://api.github.com/*) printf "%s\n" "{\"tag_name\":\"v0.2.3\"}" ;;' \
    '  */bin/rig) printf "%s\n" "#!/usr/bin/env bash" "exit 0" >"$4" ;;' \
    '  */man/rig.1) printf "%s\n" ".TH RIG 1 \"test\" \"Rig\" \"User Commands\"" >"$4" ;;' \
    '  *) exit 70 ;;' \
    'esac' >"$fake_bin/curl"
  chmod +x "$fake_bin/curl"

  run env \
    PATH="$fake_bin:$PATH" \
    RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man \
    RIG_TEST_CURL_LOG=$curl_log \
    "$BATS_TEST_DIRNAME/../install.sh"

  [ "$status" -eq 0 ]
  [ "$(sed -n '1p' "$curl_log")" = \
    "https://api.github.com/repos/knowledgeislands/tools-rig/releases/latest" ]
  [ "$(sed -n '2p' "$curl_log")" = \
    "https://raw.githubusercontent.com/knowledgeislands/tools-rig/v0.2.3/bin/rig" ]
  [ "$(sed -n '3p' "$curl_log")" = \
    "https://raw.githubusercontent.com/knowledgeislands/tools-rig/v0.2.3/man/rig.1" ]
}

@test "release installer rejects invalid versions before download or replacement" {
  fake_bin=$BATS_TEST_TMPDIR/invalid-installer-bin-$BATS_TEST_NUMBER
  install_bin=$BATS_TEST_TMPDIR/invalid-installed-bin-$BATS_TEST_NUMBER
  install_man=$BATS_TEST_TMPDIR/invalid-installed-man-$BATS_TEST_NUMBER
  curl_marker=$BATS_TEST_TMPDIR/invalid-curl-marker-$BATS_TEST_NUMBER
  mkdir -p "$fake_bin" "$install_bin" "$install_man"
  printf '%s\n' '#!/usr/bin/env bash' 'touch "$RIG_TEST_CURL_MARKER"' 'exit 70' \
    >"$fake_bin/curl"
  chmod +x "$fake_bin/curl"
  printf '%s\n' old-rig >"$install_bin/rig"
  printf '%s\n' old-man >"$install_man/rig.1"

  run env PATH="$fake_bin:$PATH" RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man RIG_TEST_CURL_MARKER=$curl_marker \
    "$BATS_TEST_DIRNAME/../install.sh" 1.2.3
  [ "$status" -eq 2 ]
  [[ "$output" == *"version must match vX.Y.Z: 1.2.3"* ]] || false

  run env PATH="$fake_bin:$PATH" RIG_VERSION=main RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man RIG_TEST_CURL_MARKER=$curl_marker \
    "$BATS_TEST_DIRNAME/../install.sh"
  [ "$status" -eq 2 ]
  [[ "$output" == *"RIG_VERSION must match vX.Y.Z: main"* ]] || false

  run env PATH="$fake_bin:$PATH" RIG_INSTALL_DIR=$install_bin \
    RIG_MAN_INSTALL_DIR=$install_man RIG_TEST_CURL_MARKER=$curl_marker \
    "$BATS_TEST_DIRNAME/../install.sh" v0.1.0 extra
  [ "$status" -eq 2 ]
  [ ! -e "$curl_marker" ]
  [ "$(cat "$install_bin/rig")" = old-rig ]
  [ "$(cat "$install_man/rig.1")" = old-man ]
}

@test "release installer help is local and documents exact version pinning" {
  run "$BATS_TEST_DIRNAME/../install.sh" --help

  [ "$status" -eq 0 ]
  [ "$output" = "Usage: ./install.sh [vX.Y.Z|--link]

Install the latest immutable Rig release, pin an exact release, or link this development checkout." ]
}

@test "invalid syntax is namespaced and exits two" {
  run "$RIG" unknown --help

  [ "$status" -eq 2 ]
  [[ "$output" == *"rig: error: unknown command: unknown"* ]] || false
}

@test "the executable is sourceable without dispatching the public CLI" {
  run bash -c '. "$1"; printf "sourced:%s\n" "$RIG_VERSION"' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = "sourced:0.9.1+dev" ]
}

@test "configuration loads only the XDG root and bytewise ordered fragments" {
  mkdir -p "$TEST_HOME/.config/rig"
  printf '%s\n' '[rig]' 'schema = 1' 'default-profile = "elsewhere"' \
    >"$TEST_HOME/.config/rig/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"no configuration sources under: $CONFIG_HOME"* ]] || false

  write_minimal_config
  mv "$CONFIG_HOME/rig.toml" "$CONFIG_HOME/conf.d/20-complete.toml"
  run_loader
  [ "$status" -eq 0 ]
  rm "$CONFIG_HOME/conf.d/20-complete.toml"

  write_minimal_config
  printf '%s\n' \
    '[category.shared]' \
    'name = "First"' \
    'purpose = "First declaration"' >"$CONFIG_HOME/conf.d/B.toml"
  printf '%s\n' \
    '[category.shared]' \
    'name = "Second"' \
    'purpose = "Second declaration"' >"$CONFIG_HOME/conf.d/a.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" LC_ALL=C \
    bash -c '. "$1"; rig_load_config' _ "$RIG"

  [ "$status" -eq 2 ]
  [[ "$output" == *"a.toml:1: duplicate section [category.shared]"* ]] || false

  rm "$CONFIG_HOME/conf.d/a.toml"
  printf '%s\n' '[rig]' 'schema = 1' 'default-profile = "default"' \
    >"$CONFIG_HOME/conf.d/root-again.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"root-again.toml:1: duplicate section [rig]"* ]] || false
}

@test "literal values are inert and only declared path fields expand leading tilde" {
  marker=$BATS_TEST_TMPDIR/executed
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Literals"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "Keep = and # literally"' \
    "rationale = \"\$(touch $marker) # stays literal\"" \
    'platforms = ["mac os", "linux,bsd"]' \
    'install.provider = "custom"' \
    'install.kind = "executable"' \
    'install.locator = "~/literal # locator = value"' \
    '[profile.default]' \
    'kind = "view"' \
    'tools = ["alpha"]' \
    '[provider.custom]' \
    'adapter = "custom"' \
    'executable = "~/bin/provider"' \
    'capabilities = ["observe", "apply"]' \
    'arguments = ["two words", "comma,kept"]' \
    >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    rig_get_value tool.alpha rationale; printf "rationale=%s\n" "$RIG_VALUE"
    rig_get_value tool.alpha platform 1; printf "platform-1=%s\n" "$RIG_VALUE"
    rig_get_value tool.alpha platform 2; printf "platform-2=%s\n" "$RIG_VALUE"
    rig_get_value provider.custom executable; printf "executable=%s\n" "$RIG_VALUE"
    rig_get_value provider.custom argument 1; printf "argument-1=%s\n" "$RIG_VALUE"
    rig_get_value provider.custom argument 2; printf "argument-2=%s\n" "$RIG_VALUE"
    rig_get_value binding.alpha.custom locator; printf "locator=%s\n" "$RIG_VALUE"
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
  [[ "$output" == *"rationale=\$(touch $marker) # stays literal"* ]] || false
  [[ "$output" == *"platform-1=mac os"* ]] || false
  [[ "$output" == *"platform-2=linux,bsd"* ]] || false
  [[ "$output" == *"executable=$TEST_HOME/bin/provider"* ]] || false
  [[ "$output" == *"argument-1=two words"* ]] || false
  [[ "$output" == *"argument-2=comma,kept"* ]] || false
  [[ "$output" == *"locator=~/literal # locator = value"* ]] || false
}

@test "schema list fields preserve each declared item boundary" {
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Repeated fields"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "Exercise relationships"' \
    'rationale = "Keep relationship types distinct"' \
    'platforms = ["any"]' \
    'requires = ["beta"]' \
    'related = ["gamma"]' \
    'alternatives = ["beta"]' \
    'install.provider = "native"' \
    'install.kind = "formula"' \
    'install.locator = "alpha"' \
    'install.platforms = ["any"]' \
    'install.arguments = ["--install value"]' \
    '[tool.beta]' \
    'name = "Beta"' \
    'category = "core"' \
    'purpose = "Dependency"' \
    'rationale = "Required fixture"' \
    'platforms = ["any"]' \
    '[tool.gamma]' \
    'name = "Gamma"' \
    'category = "core"' \
    'purpose = "Related tool"' \
    'rationale = "Related fixture"' \
    'platforms = ["any"]' \
    '[profile.base]' \
    'tools = ["gamma"]' \
    '[profile.default]' \
    'profiles = ["base", "base"]' \
    'tools = ["alpha", "beta"]' \
    '[provider.native]' \
    'adapter = "custom"' \
    'arguments = ["--file with spaces"]' \
    'capabilities = ["observe", "install,update"]' >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    for record in \
      "tool.alpha requires 1" \
      "tool.alpha related 1" \
      "tool.alpha alternative 1" \
      "profile.default profile 1" \
      "profile.default profile 2" \
      "profile.default tool 1" \
      "profile.default tool 2" \
      "provider.native capability 1" \
      "provider.native capability 2" \
      "binding.alpha.native argument 1"
    do
      set -- $record
      rig_get_value "$1" "$2" "$3" || exit
      printf "%s.%s.%s=%s\n" "$1" "$2" "$3" "$RIG_VALUE"
    done
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [[ "$output" == *"tool.alpha.requires.1=beta"* ]] || false
  [[ "$output" == *"tool.alpha.related.1=gamma"* ]] || false
  [[ "$output" == *"tool.alpha.alternative.1=beta"* ]] || false
  [[ "$output" == *"profile.default.profile.1=base"* ]] || false
  [[ "$output" == *"profile.default.profile.2=base"* ]] || false
  [[ "$output" == *"profile.default.tool.1=alpha"* ]] || false
  [[ "$output" == *"profile.default.tool.2=beta"* ]] || false
  [[ "$output" == *"provider.native.capability.1=observe"* ]] || false
  [[ "$output" == *"provider.native.capability.2=install,update"* ]] || false
  [[ "$output" == *"binding.alpha.native.argument.1=--install value"* ]] || false
}

@test "configuration sources are interoperable TOML with inert inline comments" {
  write_minimal_config
  sed 's/name = "Alpha"/name = "Alpha # One" # retained hash, discarded comment/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/inline.toml"
  mv "$CONFIG_HOME/inline.toml" "$CONFIG_HOME/rig.toml"

  require_toml_parser
  run "$RIG_TOML_PARSER" -c \
    'import pathlib, sys, tomllib; tomllib.loads(pathlib.Path(sys.argv[1]).read_text())' \
    "$CONFIG_HOME/rig.toml"
  [ "$status" -eq 0 ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" show alpha
  [ "$status" -eq 0 ]
  [[ "$output" == *'Name: Alpha # One'* ]] || false
}

@test "bounded TOML accepts multiline string arrays and rejects other unsupported constructs" {
  write_minimal_config
  sed "s/name = \"Core\"/name = 'Core'/" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unsupported.toml"
  mv "$CONFIG_HOME/unsupported.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *'expected TOML basic string'* ]] || false

  write_minimal_config
  sed 's/schema = 1/schema = 1.0/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unsupported.toml"
  mv "$CONFIG_HOME/unsupported.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"field 'schema' must be a decimal integer"* ]] || false

  write_minimal_config
  sed 's/platforms = \["any"\]/platforms = [1]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unsupported.toml"
  mv "$CONFIG_HOME/unsupported.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *'TOML arrays must contain basic strings'* ]] || false

  write_minimal_config
  sed 's/name = "Core"/name = "\\u0043ore"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unsupported.toml"
  mv "$CONFIG_HOME/unsupported.toml" "$CONFIG_HOME/rig.toml"
  require_toml_parser
  run "$RIG_TOML_PARSER" -c \
    'import pathlib, sys, tomllib; tomllib.loads(pathlib.Path(sys.argv[1]).read_text())' \
    "$CONFIG_HOME/rig.toml"
  [ "$status" -eq 0 ]
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"unsupported TOML string escape '\\u'"* ]] || false

  write_minimal_config
  awk '{
    if ($0 == "tools = [\"alpha\"]") {
      print "tools = ["
      print "  \"alpha\","
      print "]"
    } else {
      print
    }
  }' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unsupported.toml"
  mv "$CONFIG_HOME/unsupported.toml" "$CONFIG_HOME/rig.toml"
  require_toml_parser
  run "$RIG_TOML_PARSER" -c \
    'import pathlib, sys, tomllib; tomllib.loads(pathlib.Path(sys.argv[1]).read_text())' \
    "$CONFIG_HOME/rig.toml"
  [ "$status" -eq 0 ]
  run_loader
  [ "$status" -eq 0 ]
}

@test "unversioned config loads while invalid legacy schema and root scalar cardinality fail closed" {
  write_minimal_config
  sed 's/schema = 1/schema = 2/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unsupported.toml"
  mv "$CONFIG_HOME/unsupported.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"unsupported schema version '2'"* ]] || false

  write_minimal_config
  sed '/schema = 1/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/missing.toml"
  mv "$CONFIG_HOME/missing.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 0 ]
  [[ "$output" != *"requires field 'schema'"* ]] || false

  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'schema = 1' \
    'default-profile = "default"' >"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"duplicate field 'schema'"* ]] || false
}

@test "unknown grammar and malformed records fail closed" {
  write_minimal_config
  printf '%s\n' '[mystery.nope]' 'name = "No"' >>"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid section identity [mystery.nope]"* ]] || false

  write_minimal_config
  printf '%s\n' 'unknown = field' >>"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown field 'unknown'"* ]] || false

  printf '%s\n' 'schema = 1' >"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"field appears before a section"* ]] || false

  printf '%s\n' '[rig]' 'not a record' >"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"malformed record"* ]] || false
}

@test "section identities are strict and unique" {
  invalid_sections=(
    'category.Upper'
    'category.'
    'category.two.parts'
    'category.has space'
    'category.2fast'
    'binding.alpha'
    'binding.alpha.native.extra'
  )

  for section in "${invalid_sections[@]}"; do
    write_minimal_config
    printf '[%s]\n' "$section" >>"$CONFIG_HOME/rig.toml"
    run_loader
    [ "$status" -eq 2 ]
    [[ "$output" == *"invalid section identity [$section]"* ]] || false
  done

  write_minimal_config
  printf '%s\n' '[category.core]' 'name = "Again"' 'purpose = "Duplicate"' >>"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"duplicate section [category.core]"* ]] || false
}

@test "required catalogue and provider adapter fields are validated" {
  write_minimal_config
  sed '/rationale =/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/missing.toml"
  mv "$CONFIG_HOME/missing.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"[tool.alpha] requires field 'rationale'"* ]] || false

  write_minimal_config
  sed '/platforms =/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/missing.toml"
  mv "$CONFIG_HOME/missing.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"[tool.alpha] requires field 'platform'"* ]] || false

  write_minimal_config
  printf '%s\n' '[provider.runner]' >>"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"[provider.runner] requires field 'adapter'"* ]] || false
}

@test "canonical built-in providers are implicit and infer their capabilities" {
  local native_bin native_log

  write_minimal_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    rig_provider_has_capability homebrew observe || exit
    rig_provider_has_capability homebrew apply || exit
    rig_provider_has_capability launchd resource-observe || exit
    rig_provider_has_capability launchd resource-apply || exit
    rig_provider_has_capability launchd resource-retire || exit
    printf "%s\n" inferred
  ' _ "$RIG"
  [ "$status" -eq 0 ]
  [ "$output" = inferred ]

  native_bin=$BATS_TEST_TMPDIR/implicit-native-bin-$BATS_TEST_NUMBER
  native_log=$BATS_TEST_TMPDIR/implicit-native-log-$BATS_TEST_NUMBER
  mkdir -p "$native_bin"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$*" >>"$RIG_NATIVE_LOG"' \
    'case "$1" in list) exit 1 ;; esac' >"$native_bin/brew"
  chmod +x "$native_bin/brew"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" PATH="$native_bin:$PATH" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'alpha\thomebrew\tmissing\t-'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" PATH="$native_bin:$PATH" "$RIG" apply
  [ "$status" -eq 0 ]
  grep -F 'install --formula alpha' "$native_log"

  printf '%s\n' '[provider.homebrew]' 'arguments = ["--literal"]' >>"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 0 ]

  sed '/^tools = \["alpha"\]$/a\
services = ["daemon"]' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/launchd.toml"
  printf '%s\n' \
    '[service.daemon]' \
    'name = "Daemon"' \
    'purpose = "Exercise implicit launchd resolution."' \
    'rationale = "Launchd is a canonical built-in identity."' \
    'provider = "launchd"' \
    'locator = "example.test.daemon"' \
    'platforms = ["macos"]' \
    'desired-state = "running"' \
    'program = ["/usr/bin/true"]' >>"$CONFIG_HOME/launchd.toml"
  mv "$CONFIG_HOME/launchd.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 0 ]
}

@test "unknown provider adapters fail during configuration validation" {
  write_minimal_config
  printf '%s\n' '[provider.alias]' 'adapter = "invented"' \
    'capabilities = ["observe"]' >>"$CONFIG_HOME/rig.toml"

  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"[provider.alias] external provider adapter must be 'custom'"* ]] || false
}

@test "catalogue, profile, installation, and retired references are validated" {
  write_minimal_config
  sed 's/category = "core"/category = "absent"/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"references unknown category 'absent'"* ]] || false

  write_minimal_config
  awk '{ print; if ($0 ~ /^rationale =/) print "requires = [\"absent\"]" }' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"references unknown tool 'absent'"* ]] || false

  write_minimal_config
  sed 's/tools = \["alpha"\]/tools = ["absent"]/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"references unknown tool 'absent'"* ]] || false

  write_minimal_config
  printf '%s\n' \
    '[publication.site]' \
    'profile = "default"' \
    'title = "Site"' \
    'base-url = "https://example.test/"' \
    'publisher = "native"' >>"$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *'[publication.site] is retired; export a view profile with rig export --profile'* ]] || false

  write_minimal_config
  sed 's/install.provider = "homebrew"/install.provider = "absent"/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"references unknown provider 'absent'"* ]] || false

  write_minimal_config
  sed '/install.provider =/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"install metadata requires install.provider"* ]] || false
}

@test "profile and required-tool cycles fail before resolution" {
  write_minimal_config
  awk '{ print; if ($0 ~ /^\[profile.default\]$/) print "profiles = [\"default\"]" }' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/cycle.toml"
  mv "$CONFIG_HOME/cycle.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"profile cycle includes 'default'"* ]] || false

  write_minimal_config
  awk '{ print; if ($0 ~ /^rationale =/) print "requires = [\"alpha\"]" }' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/cycle.toml"
  mv "$CONFIG_HOME/cycle.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *"required-tool cycle includes 'alpha'"* ]] || false
}

@test "profiles compose and requirements resolve to a sorted platform-specific set" {
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "developer"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Test tools"' \
    '[tool.zulu]' \
    'name = "Zulu"' \
    'category = "core"' \
    'purpose = "Linux only"' \
    'rationale = "A platform fixture"' \
    'platforms = ["linux"]' \
    '[tool.beta]' \
    'name = "Beta"' \
    'category = "core"' \
    'purpose = "Required anywhere"' \
    'rationale = "A dependency fixture"' \
    'platforms = ["any"]' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "macOS tool"' \
    'rationale = "A selected fixture"' \
    'platforms = ["macos"]' \
    'requires = ["beta"]' \
    '[profile.base]' \
    'tools = ["zulu", "alpha"]' \
    '[profile.developer]' \
    'tools = ["alpha"]' \
    'profiles = ["base"]' >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    rig_resolve_profile "" macos || exit
    rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=developer\nplatform=macos\ntool=alpha\ntool=beta' ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    rig_resolve_profile base linux || exit
    rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=base\nplatform=linux\ntool=zulu' ]
}

@test "profile resolution is stable across declaration and fragment order" {
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[profile.default]' \
    'tools = ["zulu", "alpha"]' >"$CONFIG_HOME/rig.toml"
  printf '%s\n' \
    '[tool.zulu]' \
    'rationale = "Z"' \
    'platforms = ["any"]' \
    'purpose = "Z"' \
    'category = "core"' \
    'name = "Zulu"' >"$CONFIG_HOME/conf.d/20-zulu.toml"
  printf '%s\n' \
    '[tool.alpha]' \
    'platforms = ["any"]' \
    'name = "Alpha"' \
    'category = "core"' \
    'rationale = "A"' \
    'purpose = "A"' \
    '[category.core]' \
    'purpose = "Stable output"' \
    'name = "Core"' >"$CONFIG_HOME/conf.d/10-alpha.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"; rig_load_config && rig_resolve_profile default test-platform && rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=default\nplatform=test-platform\ntool=alpha\ntool=zulu' ]
}

@test "tool installation selects its declared provider when compatible" {
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Installations"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "Select an installation"' \
    'rationale = "Installation fixture"' \
 'platforms = ["macos", "linux"]' \
    'install.provider = "homebrew"' \
 'install.kind = "formula"' \
 'install.locator = "alpha"' \
 'install.platforms = ["macos"]' \
    '[profile.default]' \
    'tools = ["alpha"]' >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    rig_resolve_profile default macos || exit
    rig_resolve_bindings || exit
    rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=default\nplatform=macos\ntool=alpha\nbinding=alpha:homebrew' ]

  sed 's/install.platforms = \["macos"\]/install.platforms = ["linux"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/no-macos.toml"
  mv "$CONFIG_HOME/no-macos.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"; rig_load_config && rig_resolve_profile default macos && rig_resolve_bindings
  ' _ "$RIG"
  [ "$status" -eq 2 ]
  [[ "$output" == *"no compatible installation"* ]] || false
}

@test "descriptive tools resolve without installation metadata" {
  write_minimal_config
  sed '/^install\./d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/descriptive.toml"
  mv "$CONFIG_HOME/descriptive.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"; rig_load_config && rig_resolve_profile default macos && rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=default\nplatform=macos\ntool=alpha' ]
}

@test "installation resolution skips catalogue-only tools in a mixed profile" {
  write_minimal_config
  sed 's/tools = \["alpha"\]/tools = ["alpha", "notes"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/mixed.toml"
  mv "$CONFIG_HOME/mixed.toml" "$CONFIG_HOME/rig.toml"
  printf '%s\n' \
    '[tool.notes]' \
    'name = "Notes"' \
    'category = "core"' \
    'purpose = "Descriptive catalogue entry"' \
    'rationale = "It documents an unmaterialised choice"' \
    'platforms = ["any"]' >>"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"; rig_load_config && rig_resolve_profile default macos && rig_resolve_bindings && rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=default\nplatform=macos\ntool=alpha\nbinding=alpha:homebrew\ntool=notes' ]
}

@test "supported tools reject unavailable required tools" {
  write_minimal_config
  awk '{ print; if ($0 == "rationale = \"A dependable test tool\"") print "requires = [\"linux-only\"]" }' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/required.toml"
  mv "$CONFIG_HOME/required.toml" "$CONFIG_HOME/rig.toml"
  printf '%s\n' \
    '[tool.linux-only]' \
    'name = "Linux only"' \
    'category = "core"' \
    'purpose = "Incompatible required tool"' \
    'rationale = "It exercises the platform failure boundary"' \
    'platforms = ["linux"]' >>"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"; rig_load_config && rig_resolve_profile default macos
  ' _ "$RIG"

  [ "$status" -eq 2 ]
  [[ "$output" == *"requires 'linux-only', which does not support platform 'macos'"* ]] || false
}

@test "failed profile resolution clears prior resolved state" {
  write_minimal_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1" || exit
    rig_load_config || exit
    rig_resolve_profile default macos || exit
    rig_resolve_profile absent macos >/dev/null 2>&1
    rig_resolve_bindings
  ' _ "$RIG"

  [ "$status" -eq 2 ]
  [[ "$output" == *"a profile must be resolved before installations"* ]] || false
}

@test "installation platform any is universally compatible" {
  write_minimal_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"; rig_load_config && rig_resolve_profile default macos && rig_resolve_bindings && rig_dump_resolution
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = $'profile=default\nplatform=macos\ntool=alpha\nbinding=alpha:homebrew' ]
}

@test "status observes custom providers in stable dependency order with neutral catalogue-only tools" {
  write_orchestration_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  [ "$output" = $'Needs attention: 0 of 4 entries\nProfile: default\nPlatform: macos\nTOOL         PROVIDER  STATE           DETAIL\n-----------  --------  --------------  --------------\nbase         runner    present         -\napp          runner    present         -\nindependent  runner    present         -\nnotes        -         catalogue-only  catalogue-only\nSummary: present=3 missing=0 drifted=0 unavailable=0 unknown=0 catalogue-only=1' ]
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = $'CALL=observe:base:present\nCALL=observe:app:present\nCALL=observe:independent:present' ]
}

@test "status separates unavailable provider observations from catalogue-only tools" {
  write_orchestration_config
  sed "s#${ORCHESTRATION_PROVIDER}#$BATS_TEST_TMPDIR/absent-provider#" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unavailable.toml"
  mv "$CONFIG_HOME/unavailable.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status
  [ "$status" -eq 1 ] || false
  output_has_table_row $'base\trunner\tunavailable\texecutable-unavailable'
  output_has_table_row $'notes\t-\tcatalogue-only\tcatalogue-only'
  [[ "$output" == *'Summary: present=0 missing=0 drifted=0 unavailable=2 unknown=1 catalogue-only=1'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --format json
  [ "$status" -eq 1 ] || false
  [[ "$output" == *'"unavailable":2'*'"catalogue_only":1'* ]] || false
  [[ "$output" == *'{"id":"notes","provider":"-","state":"catalogue-only","detail":"catalogue-only"}'* ]] || false
}

@test "redirected operational work reports automatic progress without changing stdout" {
  local progress_file progress_output
  write_orchestration_config
  progress_file=$BATS_TEST_TMPDIR/progress-$BATS_TEST_NUMBER

  run bash -c 'progress_file=$1; shift; "$@" 2>"$progress_file"' _ "$progress_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PROGRESS=auto RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  [[ "$output" == 'Needs attention: '* ]] || false
  [[ "$output" != *'rig: observing'* ]] || false
  progress_output=$(<"$progress_file")
  [[ "$progress_output" == *'rig: progress: config discovery 0/1: sources running'* ]] || false
  [[ "$progress_output" == *'rig: progress: config discovery 1/1: sources succeeded'* ]] || false
  [[ "$progress_output" == *'rig: progress: config parsing finished completed=1/1'* ]] || false
  [[ "$progress_output" == *'rig: progress: resolution finished completed=2/2'* ]] || false
  [[ "$progress_output" == *'rig: progress: planning finished completed=2/2'* ]] || false
  [[ "$progress_output" == *'rig: progress: tool observation 0/4: runner:base running'* ]] || false
  [[ "$progress_output" == *'rig: progress: tool observation 1/4: runner:base succeeded'* ]] || false
  [[ "$progress_output" == *'rig: progress: tool observation 4/4: notes skipped'* ]] || false
  [[ "$progress_output" == *'rig: progress: tool observation finished completed=4/4 succeeded=3 skipped=1 failed=0'* ]] || false
  [[ "$progress_output" != *'failed completed='* ]] || false

  : >"$progress_file"
  run bash -c 'progress_file=$1; shift; "$@" 2>"$progress_file"' _ "$progress_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PROGRESS=never RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  [ ! -s "$progress_file" ]
}

@test "automatic redirected progress is live, quiet for queries, and safe with provider output" {
  local progress_file progress_output

  progress_file=$BATS_TEST_TMPDIR/progress-auto-$BATS_TEST_NUMBER
  run bash -c '
    exec 2>"$2"
    . "$1"
    RIG_PROGRESS=auto
    RIG_PROGRESS_CONTEXT=operational
    rig_progress_start applying 1 passthrough
    rig_progress_begin alpha declaration
    if grep -q "applying 0/1: alpha \[declaration\] running" "$2"; then
      printf "progress-before-provider\n"
    fi
    printf "provider-marker\n" >&2
    rig_progress_result succeeded alpha declaration
    rig_progress_finish
  ' _ "$RIG" "$progress_file"

  [ "$status" -eq 0 ]
  [ "$output" = progress-before-provider ]
  progress_output=$(<"$progress_file")
  [[ "$progress_output" == *'rig: progress: applying 0/1: alpha [declaration] running'* ]] || false
  [[ "$progress_output" == *'provider-marker'* ]] || false
  [[ "$progress_output" == *'rig: progress: applying 1/1: alpha [declaration] succeeded'* ]] || false
  [[ "$progress_output" == *'rig: progress: applying finished completed=1/1 succeeded=1 skipped=0 failed=0'* ]] || false
  [[ "$progress_output" != *$'\r'* ]] || false

  : >"$progress_file"
  run bash -c '
    exec 2>"$2"
    . "$1"
    RIG_PROGRESS=auto
    RIG_PROGRESS_CONTEXT=query
    rig_progress_start querying 1
    rig_progress_begin alpha
    rig_progress_result succeeded alpha
    rig_progress_finish
  ' _ "$RIG" "$progress_file"

  [ "$status" -eq 0 ]
  [ ! -s "$progress_file" ]
}

@test "progress counts only terminal outcomes and reports failure interruption breakdowns" {
  local progress_file progress_output

  progress_file=$BATS_TEST_TMPDIR/progress-events-$BATS_TEST_NUMBER
  run bash -c '
    exec 2>"$2"
    . "$1"
    RIG_PROGRESS=always
    RIG_PROGRESS_CONTEXT=operational
    rig_progress_start applying 2
    rig_progress_begin alpha declaration
    printf "before=%s\n" "$RIG_PROGRESS_CURRENT"
    rig_progress_result failed alpha declaration
    rig_progress_begin beta declaration
    rig_progress_result skipped beta declaration
    rig_progress_finish
  ' _ "$RIG" "$progress_file"

  [ "$status" -eq 0 ]
  [[ "$output" == *'before=0'* ]] || false
  progress_output=$(<"$progress_file")
  [[ "$progress_output" == *'applying 0/2: alpha [declaration] running'* ]] || false
  [[ "$progress_output" == *'applying 1/2: alpha [declaration] failed'* ]] || false
  [[ "$progress_output" == *'applying 2/2: beta [declaration] skipped'* ]] || false
  [[ "$progress_output" == *'finished completed=2/2 succeeded=0 skipped=1 failed=1'* ]] || false

  : >"$progress_file"
  run bash -c '
    exec 2>"$2"
    . "$1"
    RIG_PROGRESS=always
    RIG_PROGRESS_CONTEXT=operational
    rig_progress_start observing 2
    rig_progress_begin alpha
    rig_progress_result succeeded alpha
    rig_progress_begin beta
    rig_progress_interrupted
  ' _ "$RIG" "$progress_file"

  [ "$status" -eq 0 ]
  progress_output=$(<"$progress_file")
  [[ "$progress_output" == *'interrupted completed=1/2 succeeded=1 skipped=0 failed=0'* ]] || false
  [[ "$progress_output" != *'observing finished'* ]] || false
}

@test "interactive progress anchors a compact footer with truthful counters" {
  local wrapper

  wrapper=$BATS_TEST_TMPDIR/progress-terminal-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    '. "$1"' \
    'stty rows 24 cols 100 </dev/tty' \
    'export TERM=xterm-256color' \
    'RIG_PROGRESS=auto' \
    'RIG_PROGRESS_CONTEXT=operational' \
    'RIG_PROGRESS_COMMAND=apply' \
    'rig_progress_selection default macos' \
    'rig_progress_start applying 2 owned' \
    'rig_progress_begin alpha declaration' \
    'rig_progress_result succeeded alpha declaration' \
    'rig_progress_begin beta declaration' \
    'rig_progress_result skipped beta declaration' \
    'rig_progress_finish' >"$wrapper"
  chmod +x "$wrapper"

  if [ "$(uname -s)" = Darwin ]; then
    run script -q /dev/null /bin/bash "$wrapper" "$RIG"
  else
    run script -qec "/bin/bash '$wrapper' '$RIG'" /dev/null
  fi

  [ "$status" -eq 0 ]
  [[ "$output" == *'rig: apply | default/macos | applying | 0/2'* ]] || false
  [[ "$output" == *'active: alpha | ok=0 skip=0 fail=0'* ]] || false
  [[ "$output" == *'active: waiting | ok=1 skip=0 fail=0'* ]] || false
  [[ "$output" == *'active: waiting | ok=1 skip=1 fail=0'* ]] || false
  [[ "$output" == *$'\033[1;22r'* ]] || false
  [[ "$output" != *'applying finished completed='* ]] || false
  [[ "$output" != *'[declaration]'* ]] || false

  run bash -c '
    . "$1"
    RIG_PROGRESS=lines
    RIG_PROGRESS_CONTEXT=operational
    rig_progress_start applying 1
    rig_progress_begin alpha declaration
    rig_progress_result succeeded alpha declaration
    rig_progress_finish
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [[ "$output" == *'rig: progress: applying 0/1: alpha [declaration] running'* ]] || false
  [[ "$output" == *'rig: progress: applying finished completed=1/1 succeeded=1 skipped=0 failed=0'* ]] || false
}

@test "interactive progress elides long identities and clears its owned rows" {
  local wrapper long

  long=alpha-with-a-long-item-name-that-once-left-residue-behind-and-keeps-going-until-the-terminal-cannot-fit-the-entire-public-identity
  wrapper=$BATS_TEST_TMPDIR/progress-residue-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    '. "$1"' \
    'stty rows 24 cols 120 </dev/tty' \
    'export TERM=xterm-256color' \
    'RIG_PROGRESS=auto' \
    'RIG_PROGRESS_CONTEXT=operational' \
    'rig_progress_start applying 2 owned' \
    "rig_progress_begin $long declaration" \
    "rig_progress_result succeeded $long declaration" \
    'rig_progress_begin beta' \
    'rig_progress_result succeeded beta' \
    'rig_progress_finish' >"$wrapper"
  chmod +x "$wrapper"

  if [ "$(uname -s)" = Darwin ]; then
    run script -q /dev/null /bin/bash "$wrapper" "$RIG"
  else
    run script -qec "/bin/bash '$wrapper' '$RIG'" /dev/null
  fi

  [ "$status" -eq 0 ]
  [[ "$output" == *'active: alpha-with-a-long-item-name'*'... | ok='* ]] || false
  [[ "$output" != *"$long"* ]] || false
  [[ "$output" == *$'\033[24;1H\033[2Kactive: beta | ok=1 skip=0 fail=0'* ]] || false
  [[ "$output" == *'active: waiting | ok=2 skip=0 fail=0'* ]] || false
}

@test "a multi-item native phase keeps provider diagnostics with compact handoffs" {
  local wrapper

  wrapper=$BATS_TEST_TMPDIR/progress-passthrough-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    '. "$1"' \
    'stty rows 24 cols 100 </dev/tty' \
    'export TERM=xterm-256color' \
    'RIG_PROGRESS=always' \
    'RIG_PROGRESS_CONTEXT=operational' \
    'rig_progress_start applying 2 passthrough' \
    'rig_progress_begin alpha declaration' \
    'printf "Warning: Already installed alpha\n" >&2' \
    'rig_progress_result succeeded alpha declaration' \
    'printf "alpha\trunner\tcompleted\t-\tdeclaration\n"' \
    'rig_progress_begin beta declaration' \
    'rig_progress_result skipped beta declaration' \
    'rig_progress_finish' >"$wrapper"
  chmod +x "$wrapper"

  if [ "$(uname -s)" = Darwin ]; then
    run script -q /dev/null /bin/bash "$wrapper" "$RIG"
  else
    run script -qec "/bin/bash '$wrapper' '$RIG'" /dev/null
  fi

  [ "$status" -eq 0 ]
  [[ "$output" == *'rig: applying 1/2: alpha [declaration] (completed=0/2)'* ]] || false
  [[ "$output" == *'Warning: Already installed alpha'* ]] || false
  [[ "$output" == *'alpha'$'\t''runner'$'\t''completed'* ]] || false
  [[ "$output" == *'applying finished completed=2/2 succeeded=1 skipped=1 failed=0'* ]] || false
  [[ "$output" != *'[----------------]'* ]] || false
  [[ "$output" != *'alpha [declaration] succeeded'* ]] || false

  [[ "$output" != *$'\033[1;22r'* ]] || false

  run bash -c '
    . "$1"
    RIG_PROGRESS=lines
    RIG_PROGRESS_CONTEXT=operational
    rig_progress_start applying 1 passthrough
    rig_progress_begin alpha declaration
    rig_progress_result succeeded alpha declaration
    rig_progress_finish
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [[ "$output" == *'rig: progress: applying 0/1: alpha [declaration] running'* ]] || false
  [[ "$output" == *'rig: progress: applying 1/1: alpha [declaration] succeeded'* ]] || false
}

@test "automatic progress keeps query commands quiet and never exposes authored payloads" {
  local progress_file progress_output

  progress_file=$BATS_TEST_TMPDIR/progress-privacy-$BATS_TEST_NUMBER
  run bash -c '
    . "$1"
    RIG_PROGRESS=auto
    RIG_PROGRESS_CONTEXT=query
    rig_progress_start query 1
    rig_progress_begin safe-id
    rig_progress_result succeeded safe-id
    rig_progress_finish
  ' _ "$RIG" 2>"$progress_file"

  [ "$status" -eq 0 ]
  [ ! -s "$progress_file" ]

  write_orchestration_config
  run bash -c 'progress_file=$1; shift; "$@" 2>"$progress_file"' _ "$progress_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PROGRESS=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  progress_output=$(<"$progress_file")
  [[ "$progress_output" != *'provider value'* ]] || false
  [[ "$progress_output" != *'touch '* ]] || false
  [[ "$progress_output" != *"$CONFIG_HOME"* ]] || false
}

@test "application progress discloses scope before provider output and terminates failed work" {
  local progress_file progress_output running_line provider_line failed_line

  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "exit-126"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/native-exit.toml"
  mv "$CONFIG_HOME/native-exit.toml" "$CONFIG_HOME/rig.toml"
  progress_file=$BATS_TEST_TMPDIR/progress-apply-$BATS_TEST_NUMBER
  run bash -c 'progress_file=$1; shift; "$@" 2>"$progress_file"' _ "$progress_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PROGRESS=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  [ "$status" -eq 1 ]
  progress_output=$(<"$progress_file")
  [[ "$progress_output" == *'runner:base [declaration] running'* ]] || false
  [[ "$progress_output" == *'provider-marker'* ]] || false
  [[ "$progress_output" == *'runner:base [declaration] failed'* ]] || false
  [[ "$progress_output" == *'applying finished completed=3/3 succeeded=1 skipped=1 failed=1'* ]] || false
  [[ "$progress_output" != *'exit-126'* ]] || false
  running_line=$(grep -n 'runner:base \[declaration\] running' "$progress_file" | cut -d: -f1)
  provider_line=$(grep -n '^provider-marker$' "$progress_file" | cut -d: -f1)
  failed_line=$(grep -n 'runner:base \[declaration\] failed' "$progress_file" | cut -d: -f1)
  [ "$running_line" -lt "$provider_line" ]
  [ "$provider_line" -lt "$failed_line" ]
}

@test "apply reports one integrated preflight before the selected plan" {
  write_named_profile_config
  progress_file=$BATS_TEST_TMPDIR/progress-apply-$BATS_TEST_NUMBER
  run bash -c 'progress_file=$1; shift; "$@" 2>"$progress_file"' _ "$progress_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
      RIG_PROGRESS=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap --dry-run
  [ "$status" -eq 0 ]
  progress_output=$(<"$progress_file")
  [[ "$progress_output" == *'preflight 0/1: selected plan running'* ]] || false
  [[ "$progress_output" != *'bootstrap preflight'* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "doctor gives a compact healthy synthesis using observation capabilities only" {
  write_orchestration_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" doctor

  [ "$status" -eq 0 ]
  [[ "$output" == $'Verdict: healthy\nProfile: default\nSelected platform: macos\n'* ]] || false
  [[ "$output" == *'Checks: pass=9 warn=0 fail=0 skipped=1 (unit=item)'* ]] || false
  [[ "$output" == *'Summary: findings=0 present=3 catalogue-only=1 incompatible-platform=0'* ]] || false
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = $'CALL=observe:base:present\nCALL=observe:app:present\nCALL=observe:independent:present' ]
  ! grep -q '^CALL=apply:' "$ORCHESTRATION_LOG" || false
}

@test "doctor groups actionable findings while preserving shared state treatment" {
  write_orchestration_config
  sed \
    -e '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "missing"/' \
    -e '/\[tool.app\]/,/\[tool.base\]/ s/install.locator = "present"/install.locator = "drifted"/' \
 -e '/\[tool.independent\]/,/\[tool.notes\]/ s/install.locator = "present"/install.locator = "invalid-response"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/doctor-findings.toml"
  mv "$CONFIG_HOME/doctor-findings.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" doctor

  [ "$status" -eq 1 ]
  [[ "$output" == $'Verdict: unhealthy\nProfile: default\nSelected platform: macos\n'* ]] || false
  [[ "$output" == *$'Tool findings:\n  base: missing via runner (-); owner=runner; action=run-rig-apply\n  app: drifted via runner (-); owner=runner; action=review-then-run-rig-apply\n  independent: unknown via runner (invalid-response); owner=runner; action=inspect-provider-diagnostics'* ]] || false
  [[ "$output" == *'Checks: pass=6 warn=0 fail=3 skipped=1 (unit=item)'* ]] || false
  [[ "$output" == *'Summary: findings=3 present=0 catalogue-only=1 incompatible-platform=0'* ]] || false
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = $'CALL=observe:base:missing\nCALL=observe:app:drifted\nCALL=observe:independent:invalid-response' ]
}

@test "doctor reports unavailable providers without invoking mutation" {
  write_orchestration_config
  sed "s#executable = .*#executable = \"$BATS_TEST_TMPDIR/missing-doctor-provider\"#" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/doctor-unavailable.toml"
  mv "$CONFIG_HOME/doctor-unavailable.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" doctor --profile default

  [ "$status" -eq 1 ]
  [[ "$output" == *'base: unavailable via runner (executable-unavailable); owner=runner; action=install-or-configure-provider'* ]] || false
  [[ "$output" == *'Summary: findings=3 present=0 catalogue-only=1 incompatible-platform=0'* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "doctor reports inaccessible XDG application paths as configuration-owned findings" {
  write_orchestration_config
  data_path=$BATS_TEST_TMPDIR/doctor-data-file-$BATS_TEST_NUMBER
  touch "$data_path"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$data_path" \
    RIG_PLATFORM=macos RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" doctor

  [ "$status" -eq 1 ]
  [[ "$output" == *"data: $data_path; owner=configuration; action=replace-with-directory"* ]] || false
  [[ "$output" == *'Summary: findings=1 present=3 catalogue-only=1 incompatible-platform=0'* ]] || false
  ! grep -q '^CALL=apply:' "$ORCHESTRATION_LOG" || false
}

@test "doctor treats incompatible profile tools as information" {
  write_orchestration_config
  printf '%s\n' \
    '[tool.linux-only]' \
    'name = "Linux only"' \
    'category = "core"' \
    'purpose = "Exercise incompatible doctor information"' \
    'rationale = "It is intentionally absent on macOS"' \
    'platforms = ["linux"]' >>"$CONFIG_HOME/rig.toml"
  sed 's/tools = \["app", "independent", "notes"\]/tools = ["app", "independent", "notes", "linux-only"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/doctor-platform.toml"
  mv "$CONFIG_HOME/doctor-platform.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" doctor

  [ "$status" -eq 0 ]
  [[ "$output" == *'linux-only: incompatible-platform; owner=catalogue; action=none'* ]] || false
  [[ "$output" == *'Summary: findings=0 present=3 catalogue-only=1 incompatible-platform=1'* ]] || false
  [[ "$output" == *'Checks: pass=9 warn=0 fail=0 skipped=2 (unit=item)'* ]] || false
}

@test "doctor diagnoses configuration failures and reserves status 2 for invalid syntax" {
  missing_config=$BATS_TEST_TMPDIR/missing-doctor-config-$BATS_TEST_NUMBER

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" doctor
  [ "$status" -eq 1 ] || false
  [[ "$output" == *'Configuration findings:'* ]] || false
  [[ "$output" == *"no configuration sources under: $missing_config"* ]] || false

  write_orchestration_config
  printf '%s\n' '[profile.broken]' 'tools = ["absent"]' >>"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" doctor
  [ "$status" -eq 1 ] || false
  [[ "$output" == *'Configuration findings:'* ]] || false
  [[ "$output" == *"references unknown tool 'absent'"* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]

  run "$RIG" doctor --profile
  [ "$status" -eq 2 ]
  [[ "$output" == *'rig: error: usage: rig doctor [--profile NAME]'* ]] || false

  run "$RIG" doctor --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: rig doctor [--profile NAME] [--unmanaged] [--verbose] [--format text|json]"* ]] || false
}

@test "custom provider ABI preserves versioned literal argument boundaries" {
  write_orchestration_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  [ ! -e "$ORCHESTRATION_MARKER" ]
  run sed -n '1,9p' "$ORCHESTRATION_LOG"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '%s\n' \
    BEGIN \
    "ARG=provider value;\$(touch $ORCHESTRATION_MARKER)" \
    ARG=rig-provider-v1 \
    ARG=observe \
    ARG=runner \
    ARG=base \
    ARG=executable \
    ARG=present \
    CALL=observe:base:present)" ]
  grep -F 'ARG=install * value' "$ORCHESTRATION_LOG" >/dev/null
}

@test "apply custom provider ABI preserves versioned literal argument boundaries" {
  write_orchestration_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  [ "$status" -eq 0 ]
  [ ! -e "$ORCHESTRATION_MARKER" ]
  run sed -n '1,9p' "$ORCHESTRATION_LOG"
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '%s\n' \
    BEGIN \
    "ARG=provider value;\$(touch $ORCHESTRATION_MARKER)" \
    ARG=rig-provider-v1 \
    ARG=apply \
    ARG=runner \
    ARG=base \
    ARG=executable \
    ARG=present \
    CALL=apply:base:present)" ]
  grep -F 'ARG=install * value' "$ORCHESTRATION_LOG" >/dev/null
}

@test "status table rendering is aligned bounded and wraps long cells" {
  run bash -c '
    . "$1"
    rig_table_reset
    rig_table_add_column TOOL 28
    rig_table_add_column PROVIDER 18
    rig_table_add_column STATE 12
    rig_table_add_column DETAIL 56
    rig_table_add_row \
      tool-with-an-identity-longer-than-the-column \
      provider-with-a-name-longer-than-the-column \
      unavailable \
      detail-with-enough-content-to-exceed-the-deliberately-bounded-human-status-column-by-a-clear-margin
    rig_table_print
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [[ "$output" != *$'\t'* ]] || false
  [[ "$output" != *...* ]] || false
  [[ "$output" == *'unavailable'* ]] || false
  [[ "$output" == *'clear-margin'* ]] || false
  printf '%s\n' "$output" | awk 'length > 120 { exit 1 }'
}

@test "operational commands honour explicit profiles and ignore unselected providers" {
  write_orchestration_config
  printf '%s\n' \
    '[profile.focused]' \
    'tools = ["base"]' \
    '[provider.unselected]' \
    'adapter = "custom"' \
    "executable = \"$BATS_TEST_TMPDIR/missing-unselected-provider\"" \
    'capabilities = ["observe", "apply"]' >>"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status --profile focused
  [ "$status" -eq 0 ]
  [[ "$output" == $'Needs attention: 0 of 1 entry\nProfile: focused\nPlatform: macos\nTOOL  PROVIDER  STATE    DETAIL\n----  --------  -------  ------\nbase  runner    present  -'* ]] || false
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = 'CALL=observe:base:present' ]

  rm -f "$ORCHESTRATION_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile focused
  [ "$status" -eq 0 ]
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = 'CALL=apply:base:present' ]
}

@test "status accepts provider states and treats non-present bound tools as findings" {
  write_orchestration_config
  sed \
    -e '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "missing"/' \
    -e '/\[tool.app\]/,/\[tool.base\]/ s/install.locator = "present"/install.locator = "drifted"/' \
 -e '/\[tool.independent\]/,/\[tool.notes\]/ s/install.locator = "present"/install.locator = "unknown"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/states.toml"
  mv "$CONFIG_HOME/states.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'base\trunner\tmissing\t-'
  output_has_table_row $'app\trunner\tdrifted\t-'
  output_has_table_row $'independent\trunner\tunknown\t-'
  [[ "$output" == *'Summary: present=0 missing=1 drifted=1 unavailable=0 unknown=1 catalogue-only=1'* ]] || false
}

@test "status leads with a verdict naming how much needs attention and where" {
  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "missing"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/verdict.toml"
  mv "$CONFIG_HOME/verdict.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | sed -n 1p)" = 'Needs attention: 1 of 4 entries (tools 1)' ]
  [ "$(printf '%s\n' "$output" | sed -n 2p)" = 'Profile: default' ]
  output_has_table_row $'base\trunner\tmissing\t-'
  output_has_table_row $'notes\t-\tcatalogue-only\tcatalogue-only'
}

@test "status problems reports the entries that need attention and nothing else" {
  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "missing"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/problems.toml"
  mv "$CONFIG_HOME/problems.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status --problems

  [ "$status" -eq 1 ]
  [ "$(printf '%s\n' "$output" | sed -n 1p)" = 'Needs attention: 1 of 4 entries (tools 1)' ]
  output_has_table_row $'base\trunner\tmissing\t-'
  [[ "$output" != *' present '* ]] || false
  [[ "$output" != *notes* ]] || false
  [[ "$output" == *'Summary: present=2 missing=1 drifted=0 unavailable=0 unknown=0 catalogue-only=1'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status --problems --format json

  [ "$status" -eq 1 ]
  [[ "$output" == *'"healthy":false'* ]] || false
  [[ "$output" == *'{"id":"base","provider":"runner","state":"missing"'* ]] || false
  [[ "$output" == *'{"id":"app","provider":"runner","state":"present"'* ]] || false
  [[ "$output" == *'{"id":"notes","provider":"-","state":"catalogue-only","detail":"catalogue-only"}'* ]] || false
}

@test "status problems keeps a healthy verdict and omits every section it empties" {
  write_resource_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" status --problems

  [ "$status" -eq 0 ]
  [[ "$output" == 'Needs attention: 0 of '* ]] || false
  [[ "$output" != *TOOL* ]] || false
  [[ "$output" != *RESOURCE* ]] || false
  [[ "$output" != *Summary:* ]] || false
  [[ "$output" != *'Resource summary:'* ]] || false
}

@test "status converts protocol failure to unknown suppresses dependants and continues independent work" {
  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "invalid-response"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/protocol.toml"
  mv "$CONFIG_HOME/protocol.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'base\trunner\tunknown\tinvalid-response'
  output_has_table_row $'app\trunner\tunknown\tblocked-by:base'
  output_has_table_row $'independent\trunner\tpresent\t-'
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = $'CALL=observe:base:invalid-response\nCALL=observe:independent:present' ]
}

@test "status reports native observation failure without exposing provider exit as command status" {
  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "exit-7"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/native-failure.toml"
  mv "$CONFIG_HOME/native-failure.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'base\trunner\tunknown\texit:7'
  output_has_table_row $'app\trunner\tunknown\tblocked-by:base'
  output_has_table_row $'independent\trunner\tpresent\t-'
}

@test "status rejects empty and multiline provider responses" {
  local response

  for response in empty multiline; do
    write_orchestration_config
    sed "/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = \"present\"/install.locator = \"$response\"/" \
      "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/protocol-$response.toml"
    mv "$CONFIG_HOME/protocol-$response.toml" "$CONFIG_HOME/rig.toml"
    rm -f "$ORCHESTRATION_LOG"

    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
      RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

    [ "$status" -eq 1 ]
    output_has_table_row $'base\trunner\tunknown\tinvalid-response'
  done
}

@test "configuration rejects unknown adapters and status reports unavailable custom boundaries" {
  write_orchestration_config
  sed 's/adapter = "custom"/adapter = "future"/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unavailable.toml"
  mv "$CONFIG_HOME/unavailable.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status
  [ "$status" -eq 2 ]
  [[ "$output" == *"[provider.runner] external provider adapter must be 'custom'"* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]

  write_orchestration_config
  sed 's/capabilities = \["observe", "apply"\]/capabilities = ["apply"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unavailable.toml"
  mv "$CONFIG_HOME/unavailable.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'base\trunner\tunavailable\tunsupported-capability:observe'
  [ ! -e "$ORCHESTRATION_LOG" ]

  write_orchestration_config
  sed "s#executable = .*#executable = \"$BATS_TEST_TMPDIR/missing-provider\"#" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unavailable.toml"
  mv "$CONFIG_HOME/unavailable.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'base\trunner\tunavailable\texecutable-unavailable'
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "provider diagnostics remain on diagnostic channels" {
  local stdout_file stderr_file

  write_orchestration_config
  stdout_file=$BATS_TEST_TMPDIR/orchestration-stdout-$BATS_TEST_NUMBER
  stderr_file=$BATS_TEST_TMPDIR/orchestration-stderr-$BATS_TEST_NUMBER
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "diagnostics"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/diagnostics.toml"
  mv "$CONFIG_HOME/diagnostics.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" bash -c '"$1" status >"$2" 2>"$3"' \
    _ "$RIG" "$stdout_file" "$stderr_file"
  [ "$status" -eq 0 ]
  run cat "$stdout_file"
  [ "$status" -eq 0 ]
  output_has_table_row $'base\trunner\tpresent\t-'
  [[ "$output" != *'observation-diagnostic'* ]] || false
  run cat "$stderr_file"
  [ "$status" -eq 0 ]
  [ "$output" = observation-diagnostic ]

  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "diagnostics"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/diagnostics.toml"
  mv "$CONFIG_HOME/diagnostics.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" bash -c '"$1" apply >"$2" 2>"$3"' \
    _ "$RIG" "$stdout_file" "$stderr_file"
  [ "$status" -eq 0 ]
  run cat "$stdout_file"
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'base\trunner\tcompleted\t-' || false
  [[ "$output" != *'application-stdout'* ]] || false
  [[ "$output" != *'application-stderr'* ]] || false
  run cat "$stderr_file"
  [ "$status" -eq 0 ]
  [[ "$output" == *'application-stdout'* ]] || false
  [[ "$output" == *'application-stderr'* ]] || false
}

@test "apply preserves native exit detail while returning aggregate failure" {
  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "exit-126"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/native-exit.toml"
  mv "$CONFIG_HOME/native-exit.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'base\trunner\tfailed\texit:126' || false
}

@test "apply dry-run prints complete plan without invoking providers" {
  write_orchestration_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --dry-run

  [ "$status" -eq 0 ]
  [ ! -e "$ORCHESTRATION_LOG" ]
  [[ "$output" == $'Profile: default\nPlatform: macos\nOperation scope: declaration\n'* ]] || false
  rig_test_report_contains "$output" $'TOOL\tPROVIDER\tRESULT\tDETAIL\tSCOPE\nbase\trunner\tplanned\t-\tdeclaration\napp\trunner\tplanned\t-\tdeclaration\nindependent\trunner\tplanned\t-\tdeclaration\nnotes\t-\tskipped\tcatalogue-only\tdeclaration' || false
  [[ "$output" == *'Summary: planned=3 completed=0 failed=0 skipped=1' ]] || false
}

@test "apply selects explicit profiles and defaults without bootstrap metadata" {
  local bootstrap_output apply_output

  write_named_profile_config
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap --dry-run
  [ "$status" -eq 0 ]
  bootstrap_output=$output
  [[ "$output" == $'Profile: bootstrap\nPlatform: macos'* ]] || false
  rig_test_report_contains "$output" $'base\trunner\tplanned\t-' || false
  rig_test_report_contains "$output" $'app\trunner\tplanned\t-' || false
  ! rig_test_report_contains "$output" $'independent\trunner' || false
  [ ! -e "$ORCHESTRATION_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap --dry-run
  [ "$status" -eq 0 ]
  apply_output=$output
  [ "$bootstrap_output" = "$apply_output" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile default --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == $'Profile: default\nPlatform: macos'* ]] || false

  write_orchestration_config
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  bootstrap_output=$output
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  [ "$bootstrap_output" = "$output" ]
}

@test "apply repeats the same dependency-ordered provider plan deterministically" {
  local bootstrap_output bootstrap_log

  write_named_profile_config
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap
  [ "$status" -eq 0 ]
  bootstrap_output=$output
  bootstrap_log=$(cat "$ORCHESTRATION_LOG")
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = $'CALL=apply:base:present\nCALL=apply:app:present' ]

  rm "$ORCHESTRATION_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap
  [ "$status" -eq 0 ]
  [ "$bootstrap_output" = "$output" ]
  [ "$bootstrap_log" = "$(cat "$ORCHESTRATION_LOG")" ]
}

@test "apply preserves selected-profile preflight and dependency failure boundaries" {
  write_named_profile_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "fail"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/failure.toml"
  mv "$CONFIG_HOME/failure.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap
  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'base\trunner\tfailed\texit:7' || false
  rig_test_report_contains "$output" $'app\trunner\tskipped\tblocked-by:base' || false
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = 'CALL=apply:base:fail' ]

  write_named_profile_config
  sed 's/capabilities = \["observe", "apply"\]/capabilities = ["observe"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/capability.toml"
  mv "$CONFIG_HOME/capability.toml" "$CONFIG_HOME/rig.toml"
  rm -f "$ORCHESTRATION_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply --profile bootstrap
  [ "$status" -eq 2 ]
  [[ "$output" == *"does not declare capability 'apply'"* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "retired bootstrap-profile metadata fails with apply migration guidance" {
  write_orchestration_config
  sed '/^default-profile = "default"$/a\
bootstrap-profile = "default"' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bootstrap.toml"
  mv "$CONFIG_HOME/bootstrap.toml" "$CONFIG_HOME/rig.toml"
  run_loader
  [ "$status" -eq 2 ]
  [[ "$output" == *'bootstrap-profile'* ]] || false
  [[ "$output" == *'apply'* ]] || false
}

@test "apply suppresses failed dependants while continuing independent work" {
  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "fail"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/failure.toml"
  mv "$CONFIG_HOME/failure.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'base\trunner\tfailed\texit:7' || false
  rig_test_report_contains "$output" $'app\trunner\tskipped\tblocked-by:base' || false
  rig_test_report_contains "$output" $'independent\trunner\tcompleted\t-' || false
  [[ "$output" == *'Summary: planned=3 completed=1 failed=1 skipped=2'* ]] || false
  [ "$(grep '^CALL=' "$ORCHESTRATION_LOG")" = $'CALL=apply:base:fail\nCALL=apply:independent:present' ]
}

@test "apply preflights every selected provider before mutation" {
  write_orchestration_config
 sed '/\[tool.independent\]/,/\[tool.notes\]/ s/install.provider = "runner"/install.provider = "bad"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/preflight.toml"
  printf '%s\n' \
    '[provider.bad]' \
    'adapter = "custom"' \
    "executable = \"$BATS_TEST_TMPDIR/missing-provider\"" \
    'capabilities = ["apply"]' >>"$CONFIG_HOME/preflight.toml"
  mv "$CONFIG_HOME/preflight.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  [ "$status" -eq 2 ]
  [[ "$output" == *"provider 'bad' executable is unavailable"* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "apply capabilities are exact atomic literals" {
  write_orchestration_config
  sed 's/capabilities = \["observe", "apply"\]/capabilities = ["observe,apply"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/capability.toml"
  mv "$CONFIG_HOME/capability.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  [ "$status" -eq 2 ]
  [[ "$output" == *"does not declare capability 'apply'"* ]] || false
  [ ! -e "$ORCHESTRATION_LOG" ]
}

@test "operational command help and syntax do not require configuration" {
  missing_config=$BATS_TEST_TMPDIR/missing-operational-help-$BATS_TEST_NUMBER

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" status --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: rig status [--profile NAME] [--problems] [--unmanaged] [--retired] [--format text|json]"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" apply --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: rig apply [--profile NAME] [--scope tools|skills|resources|all] [--target ID] [-n|--dry-run]"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" apply --profile bootstrap --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: rig apply [--profile NAME]"* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" apply --dry-run --dry-run
  [ "$status" -eq 2 ]
  [[ "$output" == *'usage: rig apply [--profile NAME] [--scope tools|skills|resources|all] [--target ID] [-n|--dry-run]'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$missing_config" "$RIG" apply --profile
  [ "$status" -eq 2 ]
  [[ "$output" == *'usage: rig apply [--profile NAME]'* ]] || false
}

@test "built-in adapters observe dry-run and apply with exact native commands" {
  local native_bin native_log executable
  native_bin=$BATS_TEST_TMPDIR/native-bin-$BATS_TEST_NUMBER
  native_log=$BATS_TEST_TMPDIR/native-log-$BATS_TEST_NUMBER
  mkdir -p "$native_bin"

  for executable in brew mas uv chezmoi; do
    printf '%s\n' \
      '#!/usr/bin/env bash' \
      'printf "%s" "${0##*/}" >>"$RIG_NATIVE_LOG"' \
      'for argument in "$@"; do printf "|%s" "$argument" >>"$RIG_NATIVE_LOG"; done' \
      'printf "\n" >>"$RIG_NATIVE_LOG"' \
      'case "${0##*/}:$*" in' \
      '  brew:*list*--formula*jq*) printf "jq 1.0\n" ;;' \
      '  brew:*list*--cask*visual-studio-code*) printf "visual-studio-code 1.0\n" ;;' \
      '  mas:*list*) printf "12345 Example\n" ;;' \
      '  uv:*tool*list*) printf "ruff v1.0\n" ;;' \
      'esac' >"$native_bin/$executable"
    chmod +x "$native_bin/$executable"
  done

  printf '%s\n' \
    '[rig]' 'schema = 1' 'default-profile = "default"' \
    '[category.core]' 'name = "Core"' 'purpose = "Core tools"' \
 '[tool.formula]' 'name = "Formula"' 'category = "core"' 'purpose = "Formula test"' \
 'rationale = "Formula rationale"' 'platforms = ["any"]' \
    'install.provider = "homebrew"' 'install.kind = "formula"' \
 'install.locator = "homebrew/core/jq"' 'install.arguments = ["--formula value"]' \
 '[tool.cask]' 'name = "Cask"' 'category = "core"' 'purpose = "Cask test"' \
 'rationale = "Cask rationale"' 'platforms = ["any"]' \
    'install.provider = "homebrew"' 'install.kind = "cask"' \
 'install.locator = "homebrew/cask/visual-studio-code"' \
 '[tool.store]' 'name = "Store"' 'category = "core"' 'purpose = "Store test"' \
 'rationale = "Store rationale"' 'platforms = ["any"]' \
    'install.provider = "mas"' 'install.kind = "app"' 'install.locator = "12345"' \
 '[tool.python]' 'name = "Python"' 'category = "core"' 'purpose = "Python test"' \
 'rationale = "Python rationale"' 'platforms = ["any"]' \
    'install.provider = "uv"' 'install.kind = "tool"' 'install.locator = "ruff"' \
 '[tool.dotfile]' 'name = "Dotfile"' 'category = "core"' 'purpose = "Dotfile test"' \
 'rationale = "Dotfile rationale"' 'platforms = ["any"]' \
    'install.provider = "chezmoi"' 'install.kind = "target"' \
 'install.locator = "/tmp/example target"' \
    '[profile.default]' 'tools = ["formula", "cask", "store", "python", "dotfile"]' \
    '[provider.homebrew]' 'arguments = ["--global value"]' \
    '[provider.unselected]' 'adapter = "custom"' \
    "executable = \"$BATS_TEST_TMPDIR/missing-unselected\"" 'capabilities = ["observe"]' \
 >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    PATH="$native_bin:$PATH" RIG_NATIVE_LOG="$native_log" "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'formula\thomebrew\tpresent\t-'
  output_has_table_row $'cask\thomebrew\tpresent\t-'
  output_has_table_row $'store\tmas\tpresent\t-'
  output_has_table_row $'python\tuv\tpresent\t-'
  output_has_table_row $'dotfile\tchezmoi\tpresent\t-'
  [ "$(wc -l <"$native_log" | tr -d ' ')" -eq 5 ]
  [[ "$(cat "$native_log")" == *$'brew|--global value|list|--formula|--versions|--formula value|jq\n'* ]] || false
  [[ "$(cat "$native_log")" == *$'brew|--global value|list|--cask|--versions|visual-studio-code\n'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    PATH="$native_bin:$PATH" RIG_NATIVE_LOG="$native_log" "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  [ "$(wc -l <"$native_log" | tr -d ' ')" -eq 5 ]

  : >"$native_log"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    PATH="$native_bin:$PATH" RIG_NATIVE_LOG="$native_log" "$RIG" apply
  [ "$status" -eq 0 ]
  [ "$(cat "$native_log")" = "$(printf '%s\n' \
    'brew|--global value|install|--cask|homebrew/cask/visual-studio-code' \
    'chezmoi|apply|--|/tmp/example target' \
    'brew|--global value|install|--formula|--formula value|homebrew/core/jq' \
    'uv|tool|dir' \
    'uv|tool|install|--python-preference|only-managed|ruff' \
    'mas|install|12345')" ]
}

@test "Homebrew observation preserves unqualified formula and cask identities" {
  local native native_log
  native=$BATS_TEST_TMPDIR/unqualified-brew-$BATS_TEST_NUMBER
  native_log=$BATS_TEST_TMPDIR/unqualified-brew-log-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$*" >>"$RIG_NATIVE_LOG"' \
    'exit 0' >"$native"
  chmod +x "$native"
  printf '%s\n' \
    '[rig]' 'schema = 1' 'default-profile = "default"' \
    '[category.core]' 'name = "Core"' 'purpose = "Core tools"' \
 '[tool.formula]' 'name = "Formula"' 'category = "core"' 'purpose = "Formula test"' \
 'rationale = "Formula rationale"' 'platforms = ["any"]' \
    'install.provider = "homebrew"' 'install.kind = "formula"' 'install.locator = "jq"' \
 '[tool.cask]' 'name = "Cask"' 'category = "core"' 'purpose = "Cask test"' \
 'rationale = "Cask rationale"' 'platforms = ["any"]' \
    'install.provider = "homebrew"' 'install.kind = "cask"' \
 'install.locator = "visual-studio-code"' \
    '[profile.default]' 'tools = ["formula", "cask"]' \
    '[provider.homebrew]' "executable = \"$native\"" \
 >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" "$RIG" status

  [ "$status" -eq 0 ]
  [[ "$(cat "$native_log")" == *'list --formula --versions jq'* ]] || false
  [[ "$(cat "$native_log")" == *'list --cask --versions visual-studio-code'* ]] || false
}

@test "built-in adapter native failures suppress only dependants" {
  local native native_log
  native=$BATS_TEST_TMPDIR/failing-brew-$BATS_TEST_NUMBER
  native_log=$BATS_TEST_TMPDIR/failing-brew-log-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$*" >>"$RIG_NATIVE_LOG"' \
    'case "$*" in *broken*) exit 7 ;; esac' >"$native"
  chmod +x "$native"
  printf '%s\n' \
    '[rig]' 'schema = 1' 'default-profile = "default"' \
    '[category.core]' 'name = "Core"' 'purpose = "Core tools"' \
 '[tool.base]' 'name = "Base"' 'category = "core"' 'purpose = "Base"' \
 'rationale = "Base"' 'platforms = ["any"]' \
    'install.provider = "homebrew"' 'install.kind = "formula"' 'install.locator = "broken"' \
 '[tool.app]' 'name = "App"' 'category = "core"' 'purpose = "App"' \
 'rationale = "App"' 'platforms = ["any"]' 'requires = ["base"]' \
    'install.provider = "homebrew"' 'install.kind = "formula"' 'install.locator = "app"' \
 '[tool.other]' 'name = "Other"' 'category = "core"' 'purpose = "Other"' \
 'rationale = "Other"' 'platforms = ["any"]' \
    'install.provider = "homebrew"' 'install.kind = "formula"' 'install.locator = "other"' \
    '[profile.default]' 'tools = ["app", "other"]' \
    '[provider.homebrew]' "executable = \"$native\"" \
 >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" "$RIG" apply
  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'base\thomebrew\tfailed\texit:7' || false
  rig_test_report_contains "$output" $'app\thomebrew\tskipped\tblocked-by:base' || false
  rig_test_report_contains "$output" $'other\thomebrew\tcompleted\t-' || false
  [ "$(cat "$native_log")" = "$(printf '%s\n' 'install --formula broken' 'install --formula other')" ]
}

@test "selected unavailable built-in provider fails safely before mutation" {
  local missing
  missing=$BATS_TEST_TMPDIR/missing-brew-$BATS_TEST_NUMBER
  write_minimal_config
  printf '%s\n' '[provider.homebrew]' "executable = \"$missing\"" >>"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'alpha\thomebrew\tunavailable\texecutable-unavailable'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 2 ]
  [[ "$output" == *"provider 'homebrew' executable is unavailable: $missing"* ]] || false
}

@test "direct-download verifies before atomic executable replacement and cleans failures" {
  local downloader source_file destination digest bad_digest native_log
  downloader=$BATS_TEST_TMPDIR/curl-$BATS_TEST_NUMBER
  source_file=$BATS_TEST_TMPDIR/download-source-$BATS_TEST_NUMBER
  destination=$TEST_HOME/bin/downloaded-tool
  native_log=$BATS_TEST_TMPDIR/download-log-$BATS_TEST_NUMBER
  mkdir -p "$TEST_HOME/bin"
  printf '%s\n' 'download payload' >"$source_file"
  digest=$(shasum -a 256 "$source_file")
  digest=${digest%% *}
  bad_digest=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'for argument in "$@"; do printf "ARG=%s\n" "$argument" >>"$RIG_NATIVE_LOG"; done' \
    'destination=' \
    'while [ "$#" -gt 0 ]; do' \
    '  if [ "$1" = --output ]; then destination=$2; shift 2; else shift; fi' \
    'done' \
    'cp "$RIG_DOWNLOAD_SOURCE" "$destination"' \
    'if [ -n "${RIG_UNSAFE_DESTINATION:-}" ]; then' \
    '  rm -f "$RIG_UNSAFE_DESTINATION"' \
    '  mkdir "$RIG_UNSAFE_DESTINATION"' \
    'fi' >"$downloader"
  chmod +x "$downloader"

  printf '%s\n' \
    '[rig]' 'schema = 1' 'default-profile = "default"' \
    '[category.core]' 'name = "Core"' 'purpose = "Core tools"' \
 '[tool.download]' 'name = "Download"' 'category = "core"' 'purpose = "Download test"' \
 'rationale = "Download rationale"' 'platforms = ["any"]' \
    'install.provider = "direct-download"' 'install.kind = "executable"' \
 'install.locator = "https://example.invalid/downloaded-tool"' \
 'install.destination = "~/bin/downloaded-tool"' \
 "install.checksum = \"sha256:$digest\"" \
    '[profile.default]' 'tools = ["download"]' \
    '[provider.direct-download]' "executable = \"$downloader\"" \
 >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" RIG_DOWNLOAD_SOURCE="$source_file" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'download\tdirect-download\tmissing\t-'
  [ ! -e "$native_log" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" RIG_DOWNLOAD_SOURCE="$source_file" "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  [ ! -e "$destination" ]
  [ ! -e "$native_log" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" RIG_DOWNLOAD_SOURCE="$source_file" "$RIG" apply
  [ "$status" -eq 0 ]
  [ -x "$destination" ]
  [ "$(shasum -a 256 "$destination" | sed 's/ .*//')" = "$digest" ]
  [ "$(sed -n '1,8p' "$native_log")" = "$(printf '%s\n' \
    'ARG=--fail' 'ARG=--location' 'ARG=--proto' 'ARG==https' \
    'ARG=--proto-redir' 'ARG==https' 'ARG=--silent' 'ARG=--show-error')" ]
  [ "$(sed -n '9p' "$native_log")" = 'ARG=--output' ]
  [[ "$(sed -n '10p' "$native_log")" == ARG="$destination.rig-tmp."* ]] || false
  [ "$(sed -n '11p' "$native_log")" = 'ARG=https://example.invalid/downloaded-tool' ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" RIG_DOWNLOAD_SOURCE="$source_file" "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'download\tdirect-download\tpresent\t-'

  printf '%s\n' 'existing destination' >"$destination"
  chmod 0755 "$destination"
  sed "s/sha256:$digest/sha256:$bad_digest/" "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" RIG_DOWNLOAD_SOURCE="$source_file" "$RIG" apply
  [ "$status" -eq 1 ]
  [ "$(cat "$destination")" = 'existing destination' ]
  run bash -c 'compgen -G "$1.rig-tmp.*"' _ "$destination"
  [ "$status" -ne 0 ]

  sed "s/sha256:$bad_digest/sha256:$digest/" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/race.toml"
  mv "$CONFIG_HOME/race.toml" "$CONFIG_HOME/rig.toml"
  printf '%s\n' 'existing destination' >"$destination"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_NATIVE_LOG="$native_log" RIG_DOWNLOAD_SOURCE="$source_file" \
    RIG_UNSAFE_DESTINATION="$destination" "$RIG" apply
  [ "$status" -eq 1 ]
  [ -d "$destination" ]
  [ -z "$(find "$destination" -mindepth 1 -maxdepth 1 -print -quit)" ]
}

@test "mas installations require numeric application identities" {
  write_minimal_config
  sed -e 's/provider = "homebrew"/provider = "mas"/' -e 's/kind = "formula"/kind = "app"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/mas.toml"
  mv "$CONFIG_HOME/mas.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" status

  [ "$status" -eq 2 ]
  [[ "$output" == *'mas locator must be a numeric App Store application identity'* ]] || false
}

@test "direct-download rejects unsafe or incomplete declarations before mutation" {
  local downloader destination
  downloader=$BATS_TEST_TMPDIR/curl-$BATS_TEST_NUMBER
  destination=$TEST_HOME/unsafe-destination
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' >"$downloader"
  chmod +x "$downloader"
  ln -s "$TEST_HOME/target" "$destination"
  printf '%s\n' \
    '[rig]' 'schema = 1' 'default-profile = "default"' \
    '[category.core]' 'name = "Core"' 'purpose = "Core tools"' \
 '[tool.download]' 'name = "Download"' 'category = "core"' 'purpose = "Download test"' \
 'rationale = "Download rationale"' 'platforms = ["any"]' \
    'install.provider = "direct-download"' 'install.kind = "executable"' \
 'install.locator = "https://example.invalid/downloaded-tool"' \
 "install.destination = \"$destination\"" \
 'install.checksum = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"' \
    '[profile.default]' 'tools = ["download"]' \
    '[provider.direct-download]' "executable = \"$downloader\"" \
 >"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 2 ]
  [[ "$output" == *'refuses unsafe destination'* ]] || false

  sed 's#https://#http://#' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/http.toml"
  mv "$CONFIG_HOME/http.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 2 ]
  [[ "$output" == *'direct-download locator must use HTTPS'* ]] || false

 sed -e 's#http://#https://#' -e '/^install.checksum = /d' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/incomplete.toml"
  mv "$CONFIG_HOME/incomplete.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 2 ]
  [[ "$output" == *"requires field 'checksum'"* ]] || false

 sed '/^\[profile.default\]/i\
install.checksum = "sha256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"' \
 "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/invalid-checksum.toml"
 mv "$CONFIG_HOME/invalid-checksum.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 2 ]
  [[ "$output" == *'checksum must contain 64 lowercase hexadecimal characters'* ]] || false
}

write_publication_config() {
  PUBLICATION_PROVIDER=$BATS_TEST_TMPDIR/publication-provider-$BATS_TEST_NUMBER
  PUBLICATION_MARKER=$BATS_TEST_TMPDIR/publication-provider-marker-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf invoked >"$RIG_PUBLICATION_MARKER"' >"$PUBLICATION_PROVIDER"
  chmod +x "$PUBLICATION_PROVIDER"
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "private"' \
    '[category.navigation]' \
    'name = "Navigation & Search"' \
    'purpose = "Find <things> safely"' \
    '[category.private]' \
    'name = "Private category"' \
    'purpose = "Never disclose this category"' \
    '[tool.alpha]' \
    'name = "Alpha <One>"' \
    'category = "navigation"' \
    'purpose = "Find & select"' \
    'rationale = "Safer \"choice\" for public work"' \
    'platforms = ["any"]' \
    'related = ["beta"]' \
    'alternatives = ["secret"]' \
    'install.provider = "external"' \
    'install.kind = "executable"' \
    'install.locator = "private-locator-token"' \
    'install.arguments = ["install-argument-token"]' \
    '[tool.beta]' \
    'name = "Beta"' \
    'category = "navigation"' \
    'purpose = "Browse public material"' \
    'rationale = "Complements Alpha"' \
    'platforms = ["linux"]' \
    '[tool.secret]' \
    'name = "Secret Tool"' \
    'category = "private"' \
    'purpose = "private-purpose-token"' \
    'rationale = "private-rationale-token"' \
    'platforms = ["any"]' \
    '[profile.public]' \
    'kind = "view"' \
    'name = "Kris & Rig"' \
    'tools = ["alpha", "beta"]' \
    '[profile.private]' \
    'profiles = ["public"]' \
    'tools = ["secret"]' \
    '[provider.external]' \
    'adapter = "custom"' \
    "executable = \"$PUBLICATION_PROVIDER\"" \
    'capabilities = ["observe", "apply"]' \
    'arguments = ["provider-argument-token"]' >"$CONFIG_HOME/rig.toml"
}

@test "export writes valid allow-listed versioned public data as complete tree" {
  local destination file_count
  destination=$BATS_TEST_TMPDIR/public-site-$BATS_TEST_NUMBER
  write_publication_config
  mkdir -p "$destination/obsolete"
  printf '%s\n' stale >"$destination/obsolete/stale.txt"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PUBLICATION_MARKER="$PUBLICATION_MARKER" "$RIG" export --profile public --output "$destination"

  [ "$status" -eq 0 ]
  [ "$output" = "Exported profile public to $destination" ]
  [ -f "$destination/rig.json" ]
  [ ! -L "$destination/rig.json" ]
  [ ! -e "$destination/obsolete/stale.txt" ]
  file_count=$(find "$destination" -type f | wc -l | tr -d ' ')
  [ "$file_count" -eq 1 ]
  run python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    data = json.load(source)
assert data["format"] == "rig-publication"
assert data["version"] == 1
assert data["profile"]["skills"] == []
assert data["publication"] == {
    "id": "public",
    "title": "Kris & Rig",
    "canonical_url": None,
}
assert data["profile"]["id"] == "public"
assert data["profile"]["categories"] == [{
    "id": "navigation",
    "name": "Navigation & Search",
    "purpose": "Find <things> safely",
}]
assert [tool["id"] for tool in data["profile"]["tools"]] == ["alpha", "beta"]
assert data["profile"]["tools"][0]["name"] == "Alpha <One>"
assert data["profile"]["tools"][0]["rationale"] == "Safer \"choice\" for public work"
assert data["profile"]["tools"][1]["platforms"] == ["linux"]
' "$destination/rig.json"
  [ "$status" -eq 0 ]
  ! grep -R -E 'Secret Tool|private-purpose-token|private-rationale-token|provider-manifest-token|provider-argument-token|private-locator-token|install-argument-token' "$destination" || false
  [ ! -e "$PUBLICATION_MARKER" ]
}

@test "export closes relationships over selected public tools" {
  local destination
  destination=$BATS_TEST_TMPDIR/relationship-site-$BATS_TEST_NUMBER
  write_publication_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output "$destination"

  [ "$status" -eq 0 ]
  run python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    tools = {tool["id"]: tool for tool in json.load(source)["profile"]["tools"]}
assert tools["alpha"]["relationships"]["related"] == ["beta"]
assert tools["alpha"]["relationships"]["alternatives"] == []
assert tools["beta"]["relationships"] == {
    "requires": [], "related": [], "alternatives": []
}
' "$destination/rig.json"
  [ "$status" -eq 0 ]
  ! grep -F 'secret' "$destination/rig.json" || false
}

@test "export is deterministic across declaration order and active host platform" {
  local second_config first_output second_output
  second_config=$BATS_TEST_TMPDIR/config-reordered-$BATS_TEST_NUMBER
  first_output=$BATS_TEST_TMPDIR/site-first-$BATS_TEST_NUMBER
  second_output=$BATS_TEST_TMPDIR/site-second-$BATS_TEST_NUMBER
  write_publication_config
  mkdir -p "$second_config/conf.d"
  sed -e 's/tool = alpha/tool = temporary/' \
    -e 's/tool = beta/tool = alpha/' \
    -e 's/tool = temporary/tool = beta/' \
    "$CONFIG_HOME/rig.toml" >"$second_config/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output "$first_output"
  [ "$status" -eq 0 ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$second_config" RIG_PLATFORM=linux \
    "$RIG" export --profile public --output "$second_output"
  [ "$status" -eq 0 ]
  diff -r "$first_output" "$second_output"
}

@test "export normalizes base URL as canonical publication metadata" {
  local destination
  destination=$BATS_TEST_TMPDIR/url-site-$BATS_TEST_NUMBER
  write_publication_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output "$destination" \
    --title 'Stated & titled' --base-url https://rig.example.test

  [ "$status" -eq 0 ]
  grep -F '"canonical_url": "https://rig.example.test/"' "$destination/rig.json"
  grep -F '"title": "Stated & titled"' "$destination/rig.json"
}

@test "export invokes neither external provider nor network command" {
  local destination fake_bin network_marker network_command
  destination=$BATS_TEST_TMPDIR/offline-site-$BATS_TEST_NUMBER
  fake_bin=$BATS_TEST_TMPDIR/offline-bin-$BATS_TEST_NUMBER
  network_marker=$BATS_TEST_TMPDIR/network-marker-$BATS_TEST_NUMBER
  write_publication_config
  mkdir -p "$fake_bin"
  for network_command in curl wget ssh git; do
    printf '%s\n' '#!/usr/bin/env bash' 'printf invoked >"$RIG_NETWORK_MARKER"' 'exit 97' >"$fake_bin/$network_command"
    chmod +x "$fake_bin/$network_command"
  done

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_PUBLICATION_MARKER="$PUBLICATION_MARKER" RIG_NETWORK_MARKER="$network_marker" \
    PATH="$fake_bin:$PATH" "$RIG" export --profile public --output "$destination"

  [ "$status" -eq 0 ]
  [ ! -e "$PUBLICATION_MARKER" ]
  [ ! -e "$network_marker" ]
}

@test "export rejects malformed publication URL authorities" {
  local destination invalid_url

  destination=$BATS_TEST_TMPDIR/invalid-url-site-$BATS_TEST_NUMBER
  write_publication_config
  for invalid_url in 'https://:/' 'https://:bad/' 'https://user@example.test/' 'https://example.test:bad/'; do
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
      "$RIG" export --profile public --output "$destination" --base-url "$invalid_url"

    [ "$status" -eq 2 ]
    [ ! -e "$destination" ]
  done
}

@test "export rejects unsafe output targets without altering them" {
  local regular target symlink
  regular=$BATS_TEST_TMPDIR/export-file-$BATS_TEST_NUMBER
  target=$BATS_TEST_TMPDIR/export-target-$BATS_TEST_NUMBER
  symlink=$BATS_TEST_TMPDIR/export-link-$BATS_TEST_NUMBER
  write_publication_config
  printf '%s\n' keep >"$regular"
  mkdir -p "$target"
  printf '%s\n' keep >"$target/keep.txt"
  ln -s "$target" "$symlink"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output /
  [ "$status" -eq 2 ]
  [[ "$output" == *'unsafe export output directory'* ]] || false
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output .
  [ "$status" -eq 2 ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output ..
  [ "$status" -eq 2 ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output "$regular"
  [ "$status" -eq 2 ]
  [ "$(cat "$regular")" = keep ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output "$symlink"
  [ "$status" -eq 2 ]
  [ "$(cat "$target/keep.txt")" = keep ]
}

@test "export help and syntax are local and explicit" {
  run "$RIG" export --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: rig export --profile NAME --output DIRECTORY [--title TEXT] [--base-url URL]"* ]] || false

  run "$RIG" export --profile public
  [ "$status" -eq 2 ]
  [[ "$output" == *'usage: rig export --profile NAME --output DIRECTORY [--title TEXT] [--base-url URL]'* ]] || false

  run "$RIG" export site
  [ "$status" -eq 2 ]
  [[ "$output" == *'unexpected site'* ]] || false

  run "$RIG" export --profile
  [ "$status" -eq 2 ]
  [[ "$output" == *'--profile requires a value'* ]] || false
}

@test "export refuses a profile that is not a view" {
  local destination
  destination=$BATS_TEST_TMPDIR/appliable-site-$BATS_TEST_NUMBER
  write_publication_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile private --output "$destination"
  [ "$status" -eq 2 ]
  [[ "$output" == *"profile 'private' must be a non-appliable view to export"* ]] || false
  [ ! -e "$destination" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile absent --output "$destination"
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown profile 'absent'"* ]] || false
  [ ! -e "$destination" ]
}

@test "export titles a view from its declared name" {
  local destination
  destination=$BATS_TEST_TMPDIR/default-title-$BATS_TEST_NUMBER
  write_publication_config
  sed '/^name = "Kris & Rig"$/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/untitled.toml"
  mv "$CONFIG_HOME/untitled.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" export --profile public --output "$destination"
  [ "$status" -eq 0 ]
  grep -F '"title": "public"' "$destination/rig.json"
}

write_operation_config() {
  OPERATION_LOG=$BATS_TEST_TMPDIR/operation-log-$BATS_TEST_NUMBER
  OPERATION_PROVIDER=$BATS_TEST_TMPDIR/operation-provider-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "BEGIN\n" >>"$RIG_OPERATION_LOG"' \
    'for argument in "$@"; do printf "ARG=<%s>\n" "$argument" >>"$RIG_OPERATION_LOG"; done' \
    '[ -z "${RIG_OPERATION_STDOUT:-}" ] || printf "%s\n" "$RIG_OPERATION_STDOUT"' \
    '[ -z "${RIG_OPERATION_STDERR:-}" ] || printf "%s\n" "$RIG_OPERATION_STDERR" >&2' \
    'exit "${RIG_OPERATION_EXIT:-0}"' >"$OPERATION_PROVIDER"
  chmod +x "$OPERATION_PROVIDER"

  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Core tools"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
    'purpose = "Exercise declared operations"' \
    'rationale = "Keeps host actions configuration-led"' \
    'platforms = ["macos", "linux"]' \
    '[profile.default]' \
    'tools = ["alpha"]' \
    '[provider.runner]' \
    'adapter = "custom"' \
    "executable = \"$OPERATION_PROVIDER\"" \
    'arguments = ["provider value;$(touch provider-marker)"]' \
    'capabilities = ["audit", "restart"]' \
    '[action.runner.audit]' \
    'mode = "observe"' \
    'description = "Inspect Alpha"' \
    'platforms = ["macos"]' \
    'arguments = ["configured value", "configured * literal"]' \
    'allowed-arguments = ["--verbose", "value with spaces", "semi;$(touch caller-marker)"]' \
    '[action.runner.restart]' \
    'mode = "mutate"' \
    'description = "Restart Alpha"' \
    'arguments = ["restart now"]' >"$CONFIG_HOME/rig.toml"
}

@test "sourceable action dispatch preserves literal observe and mutate arguments" {
  local expected
  write_operation_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" RIG_OPERATION_STDOUT='operation stdout' \
    RIG_OPERATION_STDERR='operation stderr' RIG_OPERATION_EXIT=7 \
    bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit -- --verbose 'value with spaces' --verbose 'semi;$(touch caller-marker)'

  [ "$status" -eq 7 ]
  [[ "$output" == *'operation stdout'* ]] || false
  [[ "$output" == *'operation stderr'* ]] || false
  expected=$(printf '%s\n' \
    'BEGIN' \
    'ARG=<provider value;$(touch provider-marker)>' \
    'ARG=<rig-provider-v1>' \
    'ARG=<observe>' \
    'ARG=<runner>' \
    'ARG=<runner>' \
    'ARG=<action>' \
    'ARG=<audit>' \
    'ARG=<configured value>' \
    'ARG=<configured * literal>' \
    'ARG=<--verbose>' \
    'ARG=<value with spaces>' \
    'ARG=<--verbose>' \
    'ARG=<semi;$(touch caller-marker)>')
  [ "$(cat "$OPERATION_LOG")" = "$expected" ]

  rm -f "$OPERATION_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=linux \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner restart

  [ "$status" -eq 0 ]
  expected=$(printf '%s\n' \
    'BEGIN' \
    'ARG=<provider value;$(touch provider-marker)>' \
    'ARG=<rig-provider-v1>' \
    'ARG=<apply>' \
    'ARG=<runner>' \
    'ARG=<runner>' \
    'ARG=<action>' \
    'ARG=<restart>' \
    'ARG=<restart now>')
  [ "$(cat "$OPERATION_LOG")" = "$expected" ]
}

@test "sourceable actions reject undeclared arguments and unsupported platforms" {
  local argument
  write_operation_config

  for argument in '' verbose '--verbose=yes' 'VALUE WITH SPACES'; do
    rm -f "$OPERATION_LOG"
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
      RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit -- "$argument"
    [ "$status" -eq 2 ]
    [[ "$output" == *'argument is not allowed'* ]] || false
    [ ! -e "$OPERATION_LOG" ]
  done

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=linux \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"action 'runner audit' not supported on platform 'linux'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner restart -- --verbose
  [ "$status" -eq 2 ]
  [ ! -e "$OPERATION_LOG" ]
}

@test "action schema rejects invalid trust declarations before invocation" {
  local original
  write_operation_config
  original=$BATS_TEST_TMPDIR/operation-original-$BATS_TEST_NUMBER
  cp "$CONFIG_HOME/rig.toml" "$original"

  sed 's/mode = "observe"/mode = "execute"/' "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"mode must be 'observe' or 'mutate'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  sed 's/allowed-arguments = \[/argument-policy = "shell" # /' \
    "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"argument-policy must be 'rig' or 'provider'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  sed 's/\[action.runner.audit\]/[action.absent.audit]/' "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"references unknown provider 'absent'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  sed 's/adapter = "custom"/adapter = "homebrew"/' "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"external provider adapter must be 'custom'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  sed '/description = "Inspect Alpha"/d' "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"requires field 'description'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  sed 's/\[action.runner.audit\]/[action.ghost.audit]/' "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *"references unknown provider 'ghost'"* ]] || false
  [ ! -e "$OPERATION_LOG" ]

  sed 's/\[action.runner.audit\]/[action.runner.audit.extra]/' "$original" >"$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *'invalid section identity [action.runner.audit.extra]'* ]] || false
  [ ! -e "$OPERATION_LOG" ]
}

@test "hidden operation dispatch preserves unavailable provider preflight" {
  write_operation_config
  sed 's|^executable = .*|executable = "/absent/provider"|' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/missing.toml"
  mv "$CONFIG_HOME/missing.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 2 ]
  [[ "$output" == *'unavailable'* ]] || false
  [ ! -e "$OPERATION_LOG" ]
}

write_inventory_config() {
  INVENTORY_PROVIDER=$BATS_TEST_TMPDIR/inventory-provider-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'set -eu' \
    '[ "$1" = rig-provider-v1 ] || exit 64' \
    'case "$2" in' \
    '  observe) printf "present\n" ;;' \
    '  inventory)' \
    '    case "${RIG_TEST_INVENTORY:-normal}" in' \
    '      exit-7) exit 7 ;;' \
    '      empty) : ;;' \
    '      mutating) printf "declared\nundeclared-one\tnative\n" ;;' \
    '      *) printf "declared\nundeclared-one\tnative\nundeclared two\n" ;;' \
    '    esac' \
    '    ;;' \
    '  *) exit 65 ;;' \
    'esac' >"$INVENTORY_PROVIDER"
  chmod +x "$INVENTORY_PROVIDER"
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Essential tools"' \
    '[tool.alpha]' \
    'name = "Alpha"' \
    'category = "core"' \
 'purpose = "Test inventory"' \
 'rationale = "A dependable test tool"' \
 'platforms = ["any"]' \
 'install.provider = "surveyor"' \
 'install.kind = "app"' \
 'install.locator = "declared"' \
    '[profile.default]' \
    'tools = ["alpha"]' \
    "[provider.surveyor]" \
    'adapter = "custom"' \
    "executable = \"$INVENTORY_PROVIDER\"" \
 'capabilities = ["observe", "inventory"]' >"$CONFIG_HOME/rig.toml"
}

@test "custom provider default executable covers every trust-boundary invocation" {
  local data_home
  RIG=${RIG_TEST_EXECUTABLE:-$RIG}
  data_home=$BATS_TEST_TMPDIR/rig-data-$BATS_TEST_NUMBER
  export RIG_STATE_HOME=$BATS_TEST_TMPDIR/rig-state-$BATS_TEST_NUMBER
  mkdir -p "$data_home/providers"

  write_orchestration_config
  cp "$ORCHESTRATION_PROVIDER" "$data_home/providers/runner"
  chmod +x "$data_home/providers/runner"
  sed '/^executable = /d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/default-provider.toml"
  mv "$CONFIG_HOME/default-provider.toml" "$CONFIG_HOME/rig.toml"
  run env -u HOME RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$data_home" \
    RIG_PLATFORM=macos RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status
  [ "$status" -eq 0 ]
  run env -u HOME RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$data_home" \
    RIG_PLATFORM=macos RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply
  [ "$status" -eq 0 ]

  write_operation_config
  cp "$OPERATION_PROVIDER" "$data_home/providers/runner"
  chmod +x "$data_home/providers/runner"
  sed '/^executable = /d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/default-provider.toml"
  mv "$CONFIG_HOME/default-provider.toml" "$CONFIG_HOME/rig.toml"
  run env -u HOME RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$data_home" \
    RIG_PLATFORM=macos RIG_OPERATION_LOG="$OPERATION_LOG" bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner audit
  [ "$status" -eq 0 ]

  write_inventory_config
  cp "$INVENTORY_PROVIDER" "$data_home/providers/surveyor"
  chmod +x "$data_home/providers/surveyor"
  sed '/^executable = /d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/default-provider.toml"
  mv "$CONFIG_HOME/default-provider.toml" "$CONFIG_HOME/rig.toml"
  run env -u HOME RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$data_home" \
    RIG_PLATFORM=macos "$RIG" status --unmanaged
  [ "$status" -eq 0 ]
  [[ "$output" == *'Unmanaged: 2'* ]] || false

}

@test "custom provider default follows XDG data home and explicit executable wins" {
  local xdg_data missing_data
  xdg_data=$BATS_TEST_TMPDIR/xdg-data-$BATS_TEST_NUMBER
  missing_data=$BATS_TEST_TMPDIR/missing-data-$BATS_TEST_NUMBER
  mkdir -p "$xdg_data/rig/providers"

  write_orchestration_config
  cp "$ORCHESTRATION_PROVIDER" "$xdg_data/rig/providers/runner"
  chmod +x "$xdg_data/rig/providers/runner"
  sed '/^executable = /d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/default-provider.toml"
  mv "$CONFIG_HOME/default-provider.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME= \
    XDG_DATA_HOME="$xdg_data" RIG_PLATFORM=macos RIG_TEST_LOG="$ORCHESTRATION_LOG" \
    "$RIG" status
  [ "$status" -eq 0 ]

  write_orchestration_config
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$missing_data" \
    XDG_DATA_HOME="$missing_data" RIG_PLATFORM=macos RIG_TEST_LOG="$ORCHESTRATION_LOG" \
    "$RIG" status
  [ "$status" -eq 0 ]
}

@test "missing custom provider default reports its exact conventional path" {
  local data_home expected
  data_home=$BATS_TEST_TMPDIR/empty-rig-data-$BATS_TEST_NUMBER
  expected=$data_home/providers/runner
  write_orchestration_config
  sed '/^executable = /d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/default-provider.toml"
  mv "$CONFIG_HOME/default-provider.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_DATA_HOME="$data_home" \
    RIG_PLATFORM=macos RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'base\trunner\tunavailable\texecutable-unavailable'
  [ ! -e "$expected" ]
}

@test "status reports observed identities that no tool installation declares" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
  output_has_table_row $'alpha\tsurveyor\tpresent\t-'
  output_has_table_row $'undeclared-one\tsurveyor\tunmanaged\tnative'
  output_has_table_row $'undeclared two\tsurveyor\tunmanaged\t-'
  [[ "$output" == *'Unmanaged: 2'* ]] || false
}

write_resource_fixture() {
  RESOURCE_LOG=$BATS_TEST_TMPDIR/resource-provider-$BATS_TEST_NUMBER.log
  RESOURCE_PROVIDER=$BATS_TEST_TMPDIR/resource-provider-$BATS_TEST_NUMBER
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'set -u' \
    'log=${RESOURCE_LOG:?}' \
    'printf "%s\n" "$*" >>"$log"' \
    'if [ "${RESOURCE_FAIL_ID:-}" = "${4:-}" ] && [ "$2" = apply-resource ]; then exit 9; fi' \
    'if [ "${RESOURCE_RETIRE_FAIL_ID:-}" = "${4:-}" ] && [ "$2" = retire-resource ]; then exit 7; fi' \
    'case "$2" in' \
    '  observe-resource) if [ "${RESOURCE_MISSING_ID:-}" = "${4:-}" ]; then printf "%s\n" missing; else printf "%s\n" present; fi ;;' \
    '  *) exit 0 ;;' \
    'esac' >"$RESOURCE_PROVIDER"
  chmod +x "$RESOURCE_PROVIDER"
  : >"$RESOURCE_LOG"
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '' \
    '[category.system]' \
    'name = "System"' \
    'purpose = "System support."' \
    '' \
    '[tool.base]' \
    'name = "Base"' \
    'category = "system"' \
    'purpose = "Support a service."' \
    'rationale = "Required by the declared service."' \
    'platforms = ["macos"]' \
    '' \
    '[provider.runner]' \
    'adapter = "custom"' \
    "executable = \"$RESOURCE_PROVIDER\"" \
    'capabilities = ["resource-observe", "resource-apply", "resource-retire"]' \
    '' \
    '[service.daemon]' \
    'name = "Test daemon"' \
    'purpose = "Exercise service reconciliation."' \
    'rationale = "Proves deferred execution stays declarative."' \
    'provider = "runner"' \
    'locator = "example.test.daemon"' \
    'platforms = ["macos"]' \
    'requires = ["base"]' \
    'desired-state = "running"' \
    'program = ["/usr/bin/example", "--literal value", "$(not-executed)"]' \
    'environment = ["SAFE=value;still-literal"]' \
    'restart-policy = "always"' \
    'start-policy = "load"' \
    'standard-output = "/tmp/example.out"' \
    'standard-error = "/tmp/example.err"' \
    '' \
    '[scheduled-job.morning]' \
    'name = "Morning"' \
    'purpose = "Exercise calendar projection."' \
    'rationale = "Proves scheduled argv is inspectable."' \
    'provider = "runner"' \
    'locator = "example.test.morning"' \
    'platforms = ["macos"]' \
    'desired-state = "enabled"' \
    'program = ["/usr/bin/true"]' \
    'schedule.calendar = ["hour=8,minute=0", "weekday=1,hour=9"]' \
    'run-policy = "scheduled-only"' \
    'priority = "background"' \
    '' \
    '[profile.default]' \
    'services = ["daemon"]' \
    'scheduled-jobs = ["morning"]' \
    '' \
    '[action.runner.restart]' \
    'mode = "mutate"' \
    'description = "Restart one selected resource."' \
    'platforms = ["macos"]' \
    'argument-policy = "provider"' \
    'resource-kinds = ["service", "scheduled-job"]' >"$CONFIG_HOME/rig.toml"
}

write_launchd_fixture() {
  LAUNCHD_LOG=$BATS_TEST_TMPDIR/launchd-log-$BATS_TEST_NUMBER
  LAUNCHD_STATE=$BATS_TEST_TMPDIR/launchd-state-$BATS_TEST_NUMBER
  LAUNCHD_COMMAND=$BATS_TEST_TMPDIR/launchctl-$BATS_TEST_NUMBER
  : >"$LAUNCHD_LOG"
  : >"$LAUNCHD_STATE"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'printf "%s\n" "$*" >>"$RIG_LAUNCHD_LOG"' \
    'verb=$1' \
    'shift' \
    'case "$verb" in' \
    '  print)' \
    '    if grep -Fxq "$1" "$RIG_LAUNCHD_STATE"; then' \
    '      printf "loaded = true\n"' \
    '      [ -z "${RIG_LAUNCHD_SERVICE_PID:-}" ] || printf "\tpid = %s\n" "$RIG_LAUNCHD_SERVICE_PID"' \
    '      exit 0' \
    '    fi' \
    '    if [ -n "${RIG_LAUNCHD_LINGER:-}" ] && [ -s "$RIG_LAUNCHD_LINGER" ] && grep -Fxq "$1" "$RIG_LAUNCHD_LINGER"; then' \
    '      grep -Fxv "$1" "$RIG_LAUNCHD_LINGER" >"$RIG_LAUNCHD_LINGER.next" || :' \
    '      mv "$RIG_LAUNCHD_LINGER.next" "$RIG_LAUNCHD_LINGER"' \
    '      printf "loaded = true\n"' \
    '      exit 0' \
    '    fi' \
    '    printf "Could not find service\n" >&2' \
    '    exit 3' \
    '    ;;' \
    '  bootstrap)' \
    '    label=${2##*/}' \
    '    label=${label%.plist}' \
    '    if [ -n "${RIG_LAUNCHD_LINGER:-}" ] && [ -s "$RIG_LAUNCHD_LINGER" ] && grep -Fxq "$1/$label" "$RIG_LAUNCHD_LINGER"; then' \
    '      printf "Bootstrap failed: 5: Input/output error\n" >&2' \
    '      exit 5' \
    '    fi' \
    '    grep -Fxq "$1/$label" "$RIG_LAUNCHD_STATE" || printf "%s/%s\n" "$1" "$label" >>"$RIG_LAUNCHD_STATE"' \
    '    ;;' \
    '  bootout)' \
    '    grep -Fxv "$1" "$RIG_LAUNCHD_STATE" >"$RIG_LAUNCHD_STATE.next" || :' \
    '    mv "$RIG_LAUNCHD_STATE.next" "$RIG_LAUNCHD_STATE"' \
    '    [ -z "${RIG_LAUNCHD_LINGER:-}" ] || printf "%s\n" "$1" >>"$RIG_LAUNCHD_LINGER"' \
    '    ;;' \
    '  kickstart) exit 0 ;;' \
    '  *) exit 64 ;;' \
    'esac' >"$LAUNCHD_COMMAND"
  chmod +x "$LAUNCHD_COMMAND"

  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '' \
    '[service.daemon]' \
    'name = "Test daemon"' \
    'purpose = "Keep A & B running."' \
    'rationale = "Exercise native launchd services."' \
    'provider = "launchd"' \
    'locator = "example.test.daemon"' \
    'platforms = ["macos"]' \
    'desired-state = "running"' \
    'program = ["~/bin/example", "--literal <value>", "$(not-executed)"]' \
    'environment = ["HOME=~", "PATH=~/bin:/usr/bin"]' \
    'associated-applications = ["com.example.Test"]' \
    'restart-policy = "always"' \
    'start-policy = "load"' \
    'standard-output = "~/Library/Logs/example.out"' \
    'standard-error = "~/Library/Logs/example.err"' \
    '' \
    '[scheduled-job.morning]' \
    'name = "Morning"' \
    'purpose = "Exercise native launchd calendars."' \
    'rationale = "Keep schedules in Rig configuration."' \
    'provider = "launchd"' \
    'locator = "example.test.morning"' \
    'platforms = ["macos"]' \
    'desired-state = "enabled"' \
    'program = ["/usr/bin/true"]' \
    'schedule.calendar = ["hour=8,minute=0", "weekday=1,hour=9"]' \
    'run-policy = "scheduled-only"' \
    'priority = "background"' \
    '' \
    '[scheduled-job.weekly]' \
    'name = "Weekly"' \
    'purpose = "Exercise a single native launchd calendar."' \
    'rationale = "One entry renders a dict where several render an array."' \
    'provider = "launchd"' \
    'locator = "example.test.weekly"' \
    'platforms = ["macos"]' \
    'desired-state = "enabled"' \
    'program = ["/usr/bin/true"]' \
    'schedule.calendar = ["weekday=1,hour=9"]' \
    'run-policy = "scheduled-only"' \
    'priority = "background"' \
    '' \
    '[profile.default]' \
    'services = ["daemon"]' \
    'scheduled-jobs = ["morning", "weekly"]' >"$CONFIG_HOME/rig.toml"
}

@test "doctor names a missing launch path as the cause of an owned port's silence" {
  local lsof_fake

  write_launchd_fixture
  lsof_fake=$BATS_TEST_TMPDIR/lsof-empty
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' >"$lsof_fake"
  chmod +x "$lsof_fake"
  sed 's|^start-policy = "load"$|start-policy = "load"\
working-directory = "~/workspaces/site"|' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/edited.toml"
  mv "$CONFIG_HOME/edited.toml" "$CONFIG_HOME/rig.toml"
  printf '%s\n' 'ports = ["site"]' >>"$CONFIG_HOME/rig.toml"
  printf '%s\n' '[port.site]' 'name = "Site"' 'purpose = "Serve the site"' 'rationale = "Stable address"' \
    'protocol = "tcp"' 'port = 4201' 'scope = "loopback"' 'mode = "required"' 'owner = "service:daemon"' \
    >>"$CONFIG_HOME/rig.toml"

  doctor() {
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
      RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
      RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
      RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
      RIG_LSOF_COMMAND="$lsof_fake" "$RIG" doctor
  }

  doctor
  [ "$status" -eq 1 ] || false
  [[ "$output" == *"service.daemon: unlaunchable (program-missing:$TEST_HOME/bin/example); owner=configuration; action=restore-launch-path"* ]] || {
    printf '%s\n' "$output" >&3; false; }
  [[ "$output" == *'port.site: missing (not-listening;cause:owner-unlaunchable); owner=service:daemon; action=restore-owner-launch-path'* ]] || false
  [[ "$output" != *'scheduled-job.morning: unlaunchable'* ]] || false

  mkdir -p "$TEST_HOME/bin"
  printf '%s\n' '#!/bin/sh' >"$TEST_HOME/bin/example"
  doctor
  [[ "$output" == *"service.daemon: unlaunchable (program-not-executable:$TEST_HOME/bin/example)"* ]] || false

  chmod +x "$TEST_HOME/bin/example"
  doctor
  [[ "$output" == *"service.daemon: unlaunchable (working-directory-missing:$TEST_HOME/workspaces/site)"* ]] || false

  mkdir -p "$TEST_HOME/workspaces/site"
  doctor
  [[ "$output" != *'unlaunchable'* ]] || false
  [[ "$output" == *'port.site: missing (not-listening); owner=service:daemon; action=start-owner'* ]] || false
  ! grep -Eq '^(bootstrap|bootout|kickstart)' "$LAUNCHD_LOG" || false
}

@test "built-in launchd observes applies and retires declared resources" {
  local daemon_plist morning_plist weekly_plist
  local daemon_contents morning_contents weekly_contents

  write_launchd_fixture
  daemon_plist=$TEST_HOME/Library/LaunchAgents/example.test.daemon.plist
  morning_plist=$TEST_HOME/Library/LaunchAgents/example.test.morning.plist
  weekly_plist=$TEST_HOME/Library/LaunchAgents/example.test.weekly.plist

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources --dry-run
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'daemon\tservice\tlaunchd\tplanned\treconcile:example.test.daemon' || false
  [[ "$output" == *'program=~/bin/example'* ]] || false
  [ ! -e "$daemon_plist" ]
  [ ! -s "$LAUNCHD_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'daemon\tservice\tlaunchd\tmissing\t-'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources
  [ "$status" -eq 0 ]
  [ -f "$daemon_plist" ]
  [ -f "$morning_plist" ]
  [ -f "$weekly_plist" ]
  daemon_contents=$(<"$daemon_plist")
  morning_contents=$(<"$morning_plist")
  weekly_contents=$(<"$weekly_plist")
  # Bats shows a failing test's own output, so an unexpected plist is legible
  # from the runner that produced it rather than only from the machine it
  # was written on.
  printf '%s\n' "$daemon_contents" "$morning_contents" "$weekly_contents"
  [[ "$daemon_contents" == *'<string>Keep A &amp; B running.</string>'* ]] || false
  [[ "$daemon_contents" == *"<string>$TEST_HOME/bin/example</string>"* ]] || false
  [[ "$daemon_contents" == *'<string>--literal &lt;value&gt;</string>'* ]] || false
  [[ "$daemon_contents" == *'<string>$(not-executed)</string>'* ]] || false
  [[ "$daemon_contents" == *"<string>$TEST_HOME/bin:/usr/bin</string>"* ]] || false
  [[ "$daemon_contents" == *'<key>KeepAlive</key>'* ]] || false
  [[ "$morning_contents" == *'<key>StartCalendarInterval</key>'* ]] || false
  [[ "$morning_contents" == *'<key>Weekday</key>'* ]] || false
  # The generated marker states rig's ownership even where a resource keeps a
  # label its own vendor defined, and the nested calendar dict of a single
  # entry indents inside the resource dict as an array of entries does.
  [[ "$daemon_contents" == *'<!-- Managed by rig from service.daemon. Generated file; rig apply replaces edits. -->'* ]] || false
  [[ "$weekly_contents" == *'<!-- Managed by rig from scheduled-job.weekly. Generated file; rig apply replaces edits. -->'* ]] || false
  [[ "$daemon_contents" == *$'  <key>AssociatedBundleIdentifiers</key>\n  <array>\n    <string>com.example.Test</string>\n  </array>'* ]] || false
  [[ "$weekly_contents" == *$'  <key>StartCalendarInterval</key>\n  <dict>\n    <key>Weekday</key>'* ]] || false
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 3 ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'daemon\tservice\tlaunchd\tpresent\t-'
  output_has_table_row $'morning\tscheduled-job\tlaunchd\tpresent\t-'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" launchd status -- service:daemon
  [ "$status" -eq 0 ]
  [[ "$output" == *'loaded = true'* ]] || false

  mkdir -p "$TEST_HOME/Library/Logs"
  printf '%s\n' stdout-line >"$TEST_HOME/Library/Logs/example.out"
  printf '%s\n' stderr-line >"$TEST_HOME/Library/Logs/example.err"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" launchd logs -- service:daemon
  [ "$status" -eq 0 ]
  [[ "$output" == *stdout-line* ]] || false
  [[ "$output" == *stderr-line* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" launchd run -- scheduled-job:morning
  [ "$status" -eq 0 ]
  grep -F 'kickstart -p gui/test/example.test.morning' "$LAUNCHD_LOG"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" launchd restart -- service:daemon
  [ "$status" -eq 0 ]
  grep -F 'kickstart -k -p gui/test/example.test.daemon' "$LAUNCHD_LOG"

  printf '\n<!-- drift -->\n' >>"$daemon_plist"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'daemon\tservice\tlaunchd\tdrifted\tplist'

  sed -e '/^\[service.daemon\]/,/^\[profile.default\]/{/^\[profile.default\]/!d;}' \
    -e 's/services = \["daemon"\]/services = []/' \
    -e 's/scheduled-jobs = \["morning", "weekly"\]/scheduled-jobs = []/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/retire.toml"
  mv "$CONFIG_HOME/retire.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources
  [ "$status" -eq 0 ]
  [ ! -e "$daemon_plist" ]
  [ ! -e "$morning_plist" ]
  [ ! -e "$weekly_plist" ]
  [ ! -s "$LAUNCHD_STATE" ]
}

@test "built-in launchd bootstraps a replaced service only once launchd releases it" {
  local plist

  write_launchd_fixture
  LAUNCHD_LINGER=$BATS_TEST_TMPDIR/launchd-linger-$BATS_TEST_NUMBER
  : >"$LAUNCHD_LINGER"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources
  [ "$status" -eq 0 ]

  # launchctl bootout returns while a service that takes a moment to exit is
  # still in the domain, and a bootstrap issued in that window fails with
  # status 5. Replacing the plist of a loaded service must therefore leave it
  # loaded, not booted out and abandoned. Each plist drifts first, because an
  # unchanged loaded resource is left alone.
  for plist in "$TEST_HOME"/Library/LaunchAgents/example.test.*.plist; do
    printf '\n<!-- drift -->\n' >>"$plist"
  done
  : >"$LAUNCHD_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    RIG_LAUNCHD_LINGER="$LAUNCHD_LINGER" RIG_LAUNCHD_UNLOAD_TIMEOUT=5 \
    "$RIG" apply --scope resources
  [ "$status" -eq 0 ]
  output_has_table_row $'daemon\tservice\tlaunchd\tcompleted\treconciled:example.test.daemon\tdeclaration'
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 3 ]
  grep -Fxq gui/test/example.test.daemon "$LAUNCHD_STATE"

  # The wait is bounded: a service that never leaves the domain is a failure
  # naming itself, not an apply that hangs.
  for plist in "$TEST_HOME"/Library/LaunchAgents/example.test.*.plist; do
    printf '\n<!-- drift -->\n' >>"$plist"
  done
  : >"$LAUNCHD_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    RIG_LAUNCHD_LINGER="$LAUNCHD_LINGER" RIG_LAUNCHD_UNLOAD_TIMEOUT=0 \
    "$RIG" apply --scope resources
  [ "$status" -eq 1 ]
  output_has_table_row $'daemon\tservice\tlaunchd\tfailed\texit:1\tdeclaration'
  output_has_table_row $'morning\tscheduled-job\tlaunchd\tfailed\texit:1\tdeclaration'
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 0 ]
}

@test "built-in launchd leaves an unchanged loaded resource alone" {
  local daemon_plist

  write_launchd_fixture
  daemon_plist=$TEST_HOME/Library/LaunchAgents/example.test.daemon.plist
  launchd_apply() {
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
      RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
      RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
      RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
      "$RIG" apply --scope resources
  }

  launchd_apply
  [ "$status" -eq 0 ]
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 3 ]

  # A full apply over an estate that already matches its declarations must not
  # restart a single job: the plist is byte-identical and each job is loaded.
  : >"$LAUNCHD_LOG"
  launchd_apply
  [ "$status" -eq 0 ]
  output_has_table_row $'daemon\tservice\tlaunchd\tcompleted\treconciled:example.test.daemon\tdeclaration'
  ! grep -Eq '^(bootout|bootstrap) ' "$LAUNCHD_LOG" || false
  [ "$(grep -c '^gui/test/' "$LAUNCHD_STATE")" -eq 3 ]

  # A drifted load state alone is reloaded without a bootout or a rewrite.
  grep -Fxv gui/test/example.test.daemon "$LAUNCHD_STATE" >"$LAUNCHD_STATE.next" || :
  mv "$LAUNCHD_STATE.next" "$LAUNCHD_STATE"
  : >"$LAUNCHD_LOG"
  launchd_apply
  [ "$status" -eq 0 ]
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 1 ]
  grep -Fq "bootstrap gui/test $daemon_plist" "$LAUNCHD_LOG"
  ! grep -q '^bootout ' "$LAUNCHD_LOG" || false

  # A drifted plist reloads only its own job.
  printf '\n<!-- drift -->\n' >>"$daemon_plist"
  : >"$LAUNCHD_LOG"
  launchd_apply
  [ "$status" -eq 0 ]
  [ "$(grep -c '^bootout ' "$LAUNCHD_LOG")" -eq 1 ]
  grep -Fxq 'bootout gui/test/example.test.daemon' "$LAUNCHD_LOG"
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 1 ]
  [[ "$(<"$daemon_plist")" != *'<!-- drift -->'* ]] || false
}

@test "built-in launchd refuses to unload the job that hosts rig" {
  local daemon_plist

  write_launchd_fixture
  daemon_plist=$TEST_HOME/Library/LaunchAgents/example.test.daemon.plist
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources
  [ "$status" -eq 0 ]

  # Every loaded job reports this test's own process, an ancestor of the rig it
  # runs, as the terminal server behind an Orca shell would be. Only the
  # drifted daemon needs a reload, and Rig must refuse it rather than boot out
  # the process it runs under.
  printf '\n<!-- drift -->\n' >>"$daemon_plist"
  : >"$LAUNCHD_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    RIG_LAUNCHD_SERVICE_PID=$$ "$RIG" apply --scope resources
  [ "$status" -eq 1 ]
  [[ "$output" == *"rig: launchd: refusing to unload example.test.daemon: its process $$ hosts this rig; run rig from a terminal outside it"* ]] || false
  output_has_table_row $'daemon\tservice\tlaunchd\tfailed\texit:1\tdeclaration'
  output_has_table_row $'morning\tscheduled-job\tlaunchd\tcompleted\treconciled:example.test.morning\tdeclaration'
  ! grep -Eq '^(bootout|bootstrap) ' "$LAUNCHD_LOG" || false
  grep -Fxq gui/test/example.test.daemon "$LAUNCHD_STATE"
  [[ "$(<"$daemon_plist")" == *'<!-- drift -->'* ]] || false

  # A job whose process is not in rig's ancestry is reloaded as before.
  : >"$LAUNCHD_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    RIG_LAUNCHD_SERVICE_PID=999999999 "$RIG" apply --scope resources
  [ "$status" -eq 0 ]
  grep -Fxq 'bootout gui/test/example.test.daemon' "$LAUNCHD_LOG"
  [ "$(grep -c '^bootstrap ' "$LAUNCHD_LOG")" -eq 1 ]
}

@test "built-in launchd rejects unsafe plist targets before invocation" {
  write_launchd_fixture
  mkdir -p "$TEST_HOME/Library" "$TEST_HOME/unsafe-launch-agents"
  ln -s "$TEST_HOME/unsafe-launch-agents" "$TEST_HOME/Library/LaunchAgents"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RIG_PLATFORM=macos \
    RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources
  [ "$status" -eq 2 ]
  [[ "$output" == *"provider 'launchd' plist directory is unsafe"* ]] || false
  [ ! -s "$LAUNCHD_LOG" ]
  [ ! -e "$BATS_TEST_TMPDIR/state/resources/macos.tsv" ]
}

@test "apply scopes stage tools and resources independently" {
  write_resource_fixture
  sed -e '/^\[tool.base\]/,/^\[provider.runner\]/ {
    /platforms = \["macos"\]/a\
install.provider = "runner"\
install.kind = "executable"\
install.locator = "base"
  }' -e 's/capabilities = \["resource-observe", "resource-apply", "resource-retire"\]/capabilities = ["observe", "apply", "resource-observe", "resource-apply", "resource-retire"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/scoped.toml"
  mv "$CONFIG_HOME/scoped.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RESOURCE_LOG="$RESOURCE_LOG" \
    RIG_PLATFORM=macos "$RIG" apply --scope tools
  [ "$status" -eq 0 ]
  grep -F 'rig-provider-v1 apply runner base executable base' "$RESOURCE_LOG"
  ! grep -F 'apply-resource' "$RESOURCE_LOG" || false
  [ ! -e "$BATS_TEST_TMPDIR/state/resources/macos.tsv" ]

  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RESOURCE_LOG="$RESOURCE_LOG" \
    RIG_PLATFORM=macos "$RIG" apply --scope resources
  [ "$status" -eq 0 ]
  ! grep -F 'rig-provider-v1 apply runner base executable base' "$RESOURCE_LOG" || false
  grep -F 'rig-provider-v1 apply-resource runner daemon service example.test.daemon' "$RESOURCE_LOG"
  grep -F 'rig-provider-v1 apply-resource runner morning scheduled-job example.test.morning' "$RESOURCE_LOG"
  [ -f "$BATS_TEST_TMPDIR/state/resources/macos.tsv" ]

  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" \
    RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" RESOURCE_LOG="$RESOURCE_LOG" \
    RIG_PLATFORM=macos "$RIG" apply --profile default --scope tools
  [ "$status" -eq 0 ]
  grep -F 'rig-provider-v1 apply runner base executable base' "$RESOURCE_LOG"
  ! grep -F 'apply-resource' "$RESOURCE_LOG" || false
}

@test "operational resources resolve through profiles and remain inert in queries" {
  write_resource_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'Services: 1\nID\tNAME\tPROVIDER\tDESIRED' || false
  rig_test_report_contains "$output" $'daemon\tTest daemon\trunner\trunning' || false
  [[ "$output" == *'Scheduled jobs: 1'* ]] || false
  rig_test_report_contains "$output" $'morning\tMorning\trunner\tenabled' || false
  [ ! -s "$RESOURCE_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" show --format json
  [ "$status" -eq 0 ]
  [[ "$output" == *'calendar:hour=8,minute=0;weekday=1,hour=9'* ]] || false
  [ ! -s "$RESOURCE_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RESOURCE_LOG="$RESOURCE_LOG" \
    RIG_PLATFORM=macos "$RIG" show service:daemon
  [ "$status" -eq 0 ]
  [[ "$output" == *'Resource: service:daemon'* ]] || false
  [[ "$output" == *'program=$(not-executed)'* ]] || false
  [[ "$output" == *'Profiles: default'* ]] || false
  [ ! -s "$RESOURCE_LOG" ]
}

@test "resource status and dry-run use literal provider records without mutation" {
  write_resource_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'daemon\tservice\trunner\tpresent\t-'
  output_has_table_row $'morning\tscheduled-job\trunner\tpresent\t-'
  grep -F 'rig-provider-v1 observe-resource runner daemon service example.test.daemon' "$RESOURCE_LOG"
  : >"$RESOURCE_LOG"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'daemon\tservice\trunner\tplanned\treconcile:example.test.daemon' || false
  [[ "$output" == *'program=--literal value'* ]] || false
  [[ "$output" == *'program=$(not-executed)'* ]] || false
  [[ "$output" == *'schedule-calendar=hour=8,minute=0'* ]] || false
  [ ! -s "$RESOURCE_LOG" ]
  [ ! -e "$BATS_TEST_TMPDIR/state/resources/macos.tsv" ]
}

@test "resource-aware actions receive selected declaration before caller arguments" {
  write_resource_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RESOURCE_LOG="$RESOURCE_LOG" \
    RIG_PLATFORM=macos bash -c 'source "$1"; shift; rig_command_run_action "$@"' _ "$RIG" runner restart -- service:daemon --follow
  [ "$status" -eq 0 ]
  run grep -F 'rig-provider-v1 apply runner runner action restart resource-v1 service daemon example.test.daemon' "$RESOURCE_LOG"
  [ "$status" -eq 0 ]
  [[ "$output" == *'program=/usr/bin/example'* ]] || false
  [[ "$output" == *' -- --follow'* ]] || false
}

@test "resource apply records managed identities and retires deleted declarations" {
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]
  [ -f "$BATS_TEST_TMPDIR/state/resources/macos.tsv" ]
  grep -F $'runner\tservice\tdaemon\texample.test.daemon' "$BATS_TEST_TMPDIR/state/resources/macos.tsv"
  grep -F $'runner\tscheduled-job\tmorning\texample.test.morning' "$BATS_TEST_TMPDIR/state/resources/macos.tsv"

  sed -e '/^\[service.daemon\]/,/^\[scheduled-job.morning\]/{/^\[scheduled-job.morning\]/!d;}' \
    -e 's/services = \["daemon"\]/services = []/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/deleted.toml"
  mv "$CONFIG_HOME/deleted.toml" "$CONFIG_HOME/rig.toml"
  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]
  grep -F 'rig-provider-v1 retire-resource runner daemon service example.test.daemon previous-managed=true' "$RESOURCE_LOG"
  ! grep -F 'retire-resource runner morning' "$RESOURCE_LOG" || false
  ! grep -F $'runner\tservice\tdaemon\t' "$BATS_TEST_TMPDIR/state/resources/macos.tsv" || false
  grep -F $'runner\tscheduled-job\tmorning\texample.test.morning' "$BATS_TEST_TMPDIR/state/resources/macos.tsv"
}

@test "profile deselection retires no resource the catalogue still declares" {
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]

  sed 's/services = \["daemon"\]/services = []/; s/scheduled-jobs = \["morning"\]/scheduled-jobs = []/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/deselected.toml"
  mv "$CONFIG_HOME/deselected.toml" "$CONFIG_HOME/rig.toml"
  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]
  ! grep -F retire-resource "$RESOURCE_LOG" || false
  grep -F $'runner\tservice\tdaemon\texample.test.daemon' "$BATS_TEST_TMPDIR/state/resources/macos.tsv"
  grep -F $'runner\tscheduled-job\tmorning\texample.test.morning' "$BATS_TEST_TMPDIR/state/resources/macos.tsv"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" status
  [ "$status" -eq 0 ]
  [[ "$output" != *retire-pending* ]] || false
}

@test "resource schema rejects unsafe calendar declarations before provider execution" {
  write_resource_fixture
  sed 's/hour=8,minute=0/hour=24,minute=0/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/invalid.toml"
  mv "$CONFIG_HOME/invalid.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RESOURCE_LOG="$RESOURCE_LOG" \
    RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"out-of-range schedule.calendar pair 'hour=24'"* ]] || false
  [ ! -s "$RESOURCE_LOG" ]
}

@test "resource apply preflights every provider before any mutation" {
  write_resource_fixture
  sed '/^\[scheduled-job.morning\]/,/^\[profile.default\]/ s/provider = "runner"/provider = "bad"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/preflight.toml"
  printf '%s\n' \
    '' \
    '[provider.bad]' \
    'adapter = "custom"' \
    "executable = \"$RESOURCE_PROVIDER\"" \
    'capabilities = ["resource-observe"]' >>"$CONFIG_HOME/preflight.toml"
  mv "$CONFIG_HOME/preflight.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 2 ]
  [[ "$output" == *"provider 'bad' does not declare capability 'resource-apply'"* ]] || false
  [ ! -s "$RESOURCE_LOG" ]
  [ ! -e "$BATS_TEST_TMPDIR/state/resources/macos.tsv" ]
}

@test "resource locator transfer renames receipt ownership without retirement" {
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]

  sed 's/\[service.daemon\]/[service.renamed]/; s/services = \["daemon"\]/services = ["renamed"]/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/renamed.toml"
  mv "$CONFIG_HOME/renamed.toml" "$CONFIG_HOME/rig.toml"
  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]
  grep -F 'rig-provider-v1 apply-resource runner renamed service example.test.daemon' "$RESOURCE_LOG"
  ! grep -F 'retire-resource runner daemon' "$RESOURCE_LOG" || false
  grep -F $'runner\tservice\trenamed\texample.test.daemon' "$BATS_TEST_TMPDIR/state/resources/macos.tsv"
  ! grep -F $'runner\tservice\tdaemon\t' "$BATS_TEST_TMPDIR/state/resources/macos.tsv" || false
}

@test "resource apply failure keeps every previous receipt row" {
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]
  sort "$BATS_TEST_TMPDIR/state/resources/macos.tsv" >"$BATS_TEST_TMPDIR/expected-receipt.tsv"

  sed 's/locator = "example.test.daemon"/locator = "example.test.daemon.changed"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/changed.toml"
  mv "$CONFIG_HOME/changed.toml" "$CONFIG_HOME/rig.toml"
  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$BATS_TEST_TMPDIR/state" \
    RESOURCE_LOG="$RESOURCE_LOG" RESOURCE_FAIL_ID=daemon RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 1 ]
  # The failure withholds retirement of the old locator, so its row stays owed.
  ! grep -F retire-resource "$RESOURCE_LOG" || false
  sort "$BATS_TEST_TMPDIR/state/resources/macos.tsv" | cmp "$BATS_TEST_TMPDIR/expected-receipt.tsv" -
}

@test "a failed resource still records the resources that completed" {
  local state_home
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/partial-state

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RESOURCE_FAIL_ID=daemon RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'morning\tscheduled-job\trunner\tcompleted' || false
  [ "$(cat "$state_home/resources/macos.tsv")" = $'runner\tscheduled-job\tmorning\texample.test.morning' ] || false
}

@test "a targeted apply keeps an undeclared receipt row until retirement succeeds" {
  local state_home receipt
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/stale-state
  receipt=$state_home/resources/macos.tsv
  mkdir -p "$state_home/resources"
  printf '%s\t%s\t%s\t%s\n' runner scheduled-job retired example.test.retired >"$receipt"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target scheduled-job:morning
  [ "$status" -eq 0 ]
  ! grep -F retire-resource "$RESOURCE_LOG" || false
  grep -Fq $'runner\tscheduled-job\tretired\texample.test.retired' "$receipt" || false
  grep -Fq $'runner\tscheduled-job\tmorning\texample.test.morning' "$receipt" || false

  : >"$RESOURCE_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply
  [ "$status" -eq 0 ]
  grep -Fq 'retire-resource runner retired scheduled-job example.test.retired' "$RESOURCE_LOG" || false
  ! grep -Fq $'\tretired\t' "$receipt" || false
  grep -Fq $'runner\tservice\tdaemon\texample.test.daemon' "$receipt" || false
}

write_retire_target_state() {
  local state_home
  state_home=$1
  mkdir -p "$state_home/resources"
  printf '%s\t%s\t%s\t%s\n' \
    runner scheduled-job gone example.test.gone \
    runner service old example.test.old \
    runner scheduled-job morning example.test.morning >"$state_home/resources/macos.tsv"
  cp "$state_home/resources/macos.tsv" "$BATS_TEST_TMPDIR/receipt-before.tsv"
}

@test "a targeted apply retires only the undeclared receipt row it names" {
  local state_home receipt
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/retire-state
  receipt=$state_home/resources/macos.tsv
  write_retire_target_state "$state_home"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --dry-run --target scheduled-job:gone
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'gone\tscheduled-job\trunner\tplanned\tretire:example.test.gone\ttarget' || false
  [[ "$output" != *'example.test.old'* ]] || false
  [[ "$output" != *$'daemon\tservice'* ]] || false
  [ ! -s "$RESOURCE_LOG" ]
  cmp "$BATS_TEST_TMPDIR/receipt-before.tsv" "$receipt"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --scope resources --target scheduled-job:gone
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'gone\tscheduled-job\trunner\tcompleted\tretired:example.test.gone\ttarget' || false
  [ "$(cat "$RESOURCE_LOG")" = 'rig-provider-v1 retire-resource runner gone scheduled-job example.test.gone previous-managed=true' ] || false
  [ "$(cat "$receipt")" = $'runner\tservice\told\texample.test.old\nrunner\tscheduled-job\tmorning\texample.test.morning' ] || false
}

@test "a targeted apply still refuses a target neither selected nor retire-pending" {
  local state_home receipt
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/refuse-state
  receipt=$state_home/resources/macos.tsv
  write_retire_target_state "$state_home"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target scheduled-job:never
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown target 'scheduled-job:never' in profile 'default'"* ]] || false
  # Only receipted kinds can be retire-pending; a setting never is.
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target setting:gone
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown target 'setting:gone'"* ]] || false

  # A receipted resource the catalogue still declares is outside this
  # selection, not retire-pending, so naming it retires nothing.
  sed 's/scheduled-jobs = \["morning"\]/scheduled-jobs = []/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/deselected.toml"
  mv "$CONFIG_HOME/deselected.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target scheduled-job:morning
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown target 'scheduled-job:morning' in profile 'default'"* ]] || false

  # Scope still intersects: a tools-only run retires nothing.
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --scope tools --target scheduled-job:gone
  [ "$status" -eq 0 ]
  [ ! -s "$RESOURCE_LOG" ]
  cmp "$BATS_TEST_TMPDIR/receipt-before.tsv" "$receipt"
}

@test "a failed targeted retirement keeps its receipt row" {
  local state_home receipt
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/fail-state
  receipt=$state_home/resources/macos.tsv
  write_retire_target_state "$state_home"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RESOURCE_RETIRE_FAIL_ID=gone RIG_PLATFORM=macos \
    "$RIG" apply --target scheduled-job:gone
  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'gone\tscheduled-job\trunner\tfailed\texit:7\ttarget' || false
  ! grep -F 'retire-resource runner old' "$RESOURCE_LOG" || false
  cmp "$BATS_TEST_TMPDIR/receipt-before.tsv" "$receipt"
}

@test "a targeted launchd retirement unloads and removes only what remains" {
  local state_home receipt left_plist
  write_launchd_fixture
  state_home=$BATS_TEST_TMPDIR/launchd-retire-state
  receipt=$state_home/resources/macos.tsv
  left_plist=$TEST_HOME/Library/LaunchAgents/example.test.left.plist
  mkdir -p "$state_home/resources" "${left_plist%/*}"
  printf '%s\t%s\t%s\t%s\n' \
    launchd scheduled-job gone example.test.gone \
    launchd service left example.test.left >"$receipt"
  printf '<plist/>\n' >"$left_plist"
  printf '%s\n' gui/test/example.test.left >"$LAUNCHD_STATE"

  # Nothing loaded and no launch file: the retirement only drops the row.
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RIG_PLATFORM=macos RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources --target scheduled-job:gone
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'gone\tscheduled-job\tlaunchd\tcompleted\tretired:example.test.gone\ttarget' || false
  ! grep -F bootout "$LAUNCHD_LOG" || false
  ! grep -F example.test.left "$LAUNCHD_LOG" || false
  [ "$(cat "$receipt")" = $'launchd\tservice\tleft\texample.test.left' ] || false
  [ -f "$left_plist" ]
  [ "$(cat "$LAUNCHD_STATE")" = gui/test/example.test.left ] || false

  # A loaded job with its launch file is unloaded, its file removed, its row dropped.
  : >"$LAUNCHD_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RIG_PLATFORM=macos RIG_LAUNCHCTL="$LAUNCHD_COMMAND" RIG_LAUNCHD_DOMAIN=gui/test \
    RIG_LAUNCHD_LOG="$LAUNCHD_LOG" RIG_LAUNCHD_STATE="$LAUNCHD_STATE" \
    "$RIG" apply --scope resources --target service:left
  [ "$status" -eq 0 ]
  grep -Fx 'bootout gui/test/example.test.left' "$LAUNCHD_LOG"
  [ ! -e "$left_plist" ]
  [ ! -s "$LAUNCHD_STATE" ]
  [ ! -s "$receipt" ]
}

@test "doctor names the targeted apply that retires one retire-pending resource" {
  local state_home
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/doctor-retire-state
  write_retire_target_state "$state_home"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *'  scheduled-job.gone: drifted (retire-pending); owner=runner; action=review-then-run: rig apply --profile default --scope resources --target scheduled-job:gone'* ]] || false
  [[ "$output" == *'  service.old: drifted (retire-pending); owner=runner; action=review-then-run: rig apply --profile default --scope resources --target service:old'* ]] || false
  ! grep -F retire-resource "$RESOURCE_LOG" || false
  cmp "$BATS_TEST_TMPDIR/receipt-before.tsv" "$state_home/resources/macos.tsv"

  # An identity the selection reuses at a new locator would reconcile, not
  # retire, under its target, so that row keeps the whole-apply action.
  printf '%s\t%s\t%s\t%s\n' runner service daemon example.test.daemon.previous \
    >>"$state_home/resources/macos.tsv"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" doctor
  [[ "$output" == *'  service.daemon: drifted (retire-pending); owner=runner; action=review-then-run-rig-apply'* ]] || false

  # A firewall retirement needs the administrator grant, so its command asks for it.
  run bash -c \
    'source "$1"; RIG_RESOLVED_PROFILE=default; RIG_RESOURCE_PLAN_SECTIONS=(); rig_retire_pending_action firewall inbound; printf "%s\n" "$RIG_VALUE"' _ "$RIG"
  [ "$output" = 'review-then-run: rig apply --profile default --scope resources --sudo --target firewall:inbound' ] || false
}

write_receipt_gap_state() {
  local state_home
  state_home=$1
  mkdir -p "$state_home/resources" "$state_home/apply-history"
  printf '%s\t%s\t%s\t%s\n' runner scheduled-job morning example.test.morning \
    >"$state_home/resources/macos.tsv"
  printf '%s\n' $'rig-apply-history\t1\t2' \
    $'scheduled-job:morning\trunner\t2\t2026-12-21T12:46:23Z\t0' \
    $'service:daemon\trunner\t1\t2026-12-21T12:46:22Z\t0' >"$state_home/apply-history/macos.tsv"
}

@test "doctor warns about applied resources the receipt lacks and names the repair" {
  local state_home
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/gap-state
  write_receipt_gap_state "$state_home"
  cp "$state_home/resources/macos.tsv" "$BATS_TEST_TMPDIR/receipt-before.tsv"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" doctor
  [[ "$output" == *'  service.daemon: unreceipted (applied-per-history); owner=rig; action=run-receipt-repair'* ]] || false
  [[ "$output" != *'scheduled-job.morning: unreceipted'* ]] || false
  [[ "$output" == *$'Receipt repair (re-applies only these resources; retires nothing):\n  rig apply --profile default --scope resources --target service:daemon'* ]] || false
  [[ "$output" == *'warn=1'* ]] || false
  ! grep -Eq 'apply-resource|retire-resource' "$RESOURCE_LOG" || false
  cmp "$BATS_TEST_TMPDIR/receipt-before.tsv" "$state_home/resources/macos.tsv"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" doctor --format json
  [[ "$output" == *'"receipt_repair":"rig apply --profile default --scope resources --target service:daemon"'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target service:daemon --scope resources
  [ "$status" -eq 0 ]
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" doctor
  [[ "$output" != *'unreceipted'* ]] || false
  [[ "$output" != *'Receipt repair'* ]] || false
}

@test "apply warns about applied resources the receipt still lacks" {
  local state_home
  write_resource_fixture
  sed '/requires = \["base"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/without-requirement.toml"
  mv "$CONFIG_HOME/without-requirement.toml" "$CONFIG_HOME/rig.toml"
  state_home=$BATS_TEST_TMPDIR/gap-apply-state
  write_receipt_gap_state "$state_home"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target scheduled-job:morning
  [ "$status" -eq 0 ]
  [[ "$output" == *'rig: warning: the resource receipt lacks 1 applied resource (service:daemon); repair: rig apply --profile default --scope resources --target service:daemon'* ]] || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_STATE_HOME="$state_home" \
    RESOURCE_LOG="$RESOURCE_LOG" RIG_PLATFORM=macos "$RIG" apply --target scheduled-job:morning --dry-run
  [[ "$output" != *'receipt lacks'* ]] || false
}

@test "status omits declared locators from the unmanaged table" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
  ! output_has_table_row $'declared\tsurveyor\tunmanaged\tnative' || false
}

@test "unmanaged locator matching remains inside provider namespace" {
  write_inventory_config
  printf '%s\n' \
    '[provider.other]' \
    'adapter = "custom"' \
    "executable = \"$INVENTORY_PROVIDER\"" \
    'capabilities = ["inventory"]' >>"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
  ! rig_test_report_contains "$output" $'declared\tsurveyor\tunmanaged' || false
  output_has_table_row $'declared\tother\tunmanaged\t-'
}

@test "unmanaged findings are informational and do not make status unhealthy" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
}

@test "status without the unmanaged flag invokes no inventory" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status

  [ "$status" -eq 0 ]
  [[ "$output" != *'Unmanaged:'* ]] || false
  [[ "$output" != *'IDENTITY'* ]] || false
}

@test "status reports an inventory native failure without exposing the provider exit" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_INVENTORY=exit-7 "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'surveyor\tunknown\texit:7' || false
  [[ "$output" == *'Unmanaged: 0'* ]] || false
}

@test "status reports an empty inventory as no unmanaged identities" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_INVENTORY=empty "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
  [[ "$output" == *'Unmanaged: 0'* ]] || false
}

@test "status reports an unavailable inventory executable without invocation" {
  write_inventory_config
  rm -f "$INVENTORY_PROVIDER"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'surveyor\tunavailable\texecutable-unavailable' || false
}

@test "providers that declare no inventory capability are never asked to enumerate" {
  write_inventory_config
  sed 's/capabilities = \["observe", "inventory"\]/capabilities = ["observe"]/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/no-inventory.toml"
  mv "$CONFIG_HOME/no-inventory.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 0 ]
  [[ "$output" == *'Unmanaged: 0'* ]] || false
}

@test "status rejects an unknown flag alongside unmanaged" {
  write_inventory_config

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged --bogus

  [ "$status" -eq 2 ]
}

@test "an artifact declared on a tool is not unmanaged whichever provider observed it" {
  write_inventory_config
  sed 's|^platforms = \["any"\]$|platforms = ["any"]\nartifacts = ["undeclared-one"]|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/artifact.toml"
  mv "$CONFIG_HOME/artifact.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 1 ]
  ! output_has_table_row $'undeclared-one\tsurveyor\tunmanaged\tnative' || false
  output_has_table_row $'undeclared two\tsurveyor\tunmanaged\t-'
  [[ "$output" == *'Unmanaged: 1'* ]] || false
}

@test "a tool may declare several artifacts" {
  write_inventory_config
  sed 's|^platforms = \["any"\]$|platforms = ["any"]\nartifacts = ["undeclared-one", "undeclared two"]|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/artifacts.toml"
  mv "$CONFIG_HOME/artifacts.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 1 ]
  [[ "$output" == *'Unmanaged: 0'* ]] || false
}

@test "private port declarations validate bounded identity intent and conflicts" {
  write_port_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'Ports: 4\nID\tNAME\tPORT\tSCOPE\tMODE\tOWNER' || false

  sed \
    -e '/^profiles = /d' \
    -e '/purpose = "Private machine intent"/a\
tools = ["alpha"]\
ports = ["required-api", "on-demand-api", "allocated-api", "free-allocation"]' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/central.toml"
  mv "$CONFIG_HOME/central.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 0 ]
  [[ "$output" == *$'Ports: 4\n'* ]] || false

  write_port_fixture

  sed 's/protocol = "tcp"/protocol = "udp"/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/invalid.toml"
  mv "$CONFIG_HOME/invalid.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"protocol must be 'tcp'"* ]] || false

  write_port_fixture
  sed 's/port = 4101/port = 65536/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/invalid.toml"
  mv "$CONFIG_HOME/invalid.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *'port must be between 1 and 65535'* ]] || false

  write_port_fixture
  sed 's/owner = "tool:alpha"/owner = "alpha"/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/invalid.toml"
  mv "$CONFIG_HOME/invalid.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *'owner must be a qualified declaration reference'* ]] || false

  write_port_fixture
  sed 's/port = 4102/port = 4101/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/invalid.toml"
  mv "$CONFIG_HOME/invalid.toml" "$CONFIG_HOME/rig.toml"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"conflicts with [port."* ]] || false
}

@test "port queries are inert and explain item-owned private intent" {
  write_port_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    "$RIG" show port:required-api
  [ "$status" -eq 0 ]
  [[ "$output" == *$'Resource: port:required-api\nKind: port\nID: required-api\nProfiles: default, public'* ]] || false
  [[ "$output" == *$'protocol=tcp\nport=4101\nscope=loopback\nmode=required\nowner=tool:alpha'* ]] || false
  [ ! -e "$PORT_LSOF_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" "$RIG" show
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'required-api\tRequired API\t4101\tloopback\trequired\ttool:alpha' || false
  [ ! -e "$PORT_LSOF_LOG" ]
}

@test "port ownership resolves service programs and interpreted tool command lines" {
  write_port_fixture
  printf '%s\n' \
    '[tool.headroom]' \
    'name = "Headroom"' \
    'category = "core"' \
    'purpose = "Exercise interpreted tool ownership"' \
    'rationale = "The package identity appears in its interpreter environment."' \
    'platforms = ["macos"]' \
    'profiles = ["default"]' \
    'install.provider = "uv"' \
    'install.kind = "tool"' \
    'install.locator = "headroom-ai[all]"' \
    'install.platforms = ["macos"]' \
    '[service.mcporter]' \
    'name = "mcporter"' \
    'purpose = "Exercise interpreted service ownership"' \
    'rationale = "The service program follows an interpreter in process argv."' \
    'provider = "launchd"' \
    'locator = "example.mcporter"' \
    'platforms = ["macos"]' \
    'profiles = ["default"]' \
    'desired-state = "running"' \
    'program = ["~/bin/mcporter-proxy", "serve", "--http", "3333"]' \
    'restart-policy = "always"' \
    'start-policy = "load"' >>"$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" bash -c '
    . "$1"
    rig_load_config || exit
    rig_resolve_profile default macos || exit
    rig_resolve_bindings || exit
    rig_build_plan || exit
    rig_expected_owner_identity tool:headroom || exit
    printf "tool=%s:%s\n" "$RIG_OWNER_IDENTITY" "$RIG_OWNER_COMMAND"
    rig_owner_matches_listener \
      "/Users/test/.local/share/uv/tools/headroom-ai/bin/python -m headroom.cli --host --port 8787" \
      python "$RIG_OWNER_IDENTITY" "$RIG_OWNER_COMMAND" || exit
    rig_expected_owner_identity service:mcporter || exit
    printf "service=%s:%s\n" "$RIG_OWNER_IDENTITY" "$RIG_OWNER_COMMAND"
    rig_owner_matches_listener \
      "/opt/homebrew/opt/node/bin/node $HOME/bin/mcporter-proxy serve --http 3333" \
      node "$RIG_OWNER_IDENTITY" "$RIG_OWNER_COMMAND" || exit
  ' _ "$RIG"

  [ "$status" -eq 0 ]
  [ "$output" = "$(printf 'tool=headroom-ai:headroom-ai\nservice=%s/bin/mcporter-proxy:mcporter-proxy' "$TEST_HOME")" ]
}

@test "status observes private ports once and reports mode scope owner and unmanaged listeners" {
  write_port_fixture
  listener_output=$'p101\ncnode\nn127.0.0.1:4101 (LISTEN)\np102\ncpython\nn*:4102 (LISTEN)\np103\ncforeign\nn127.0.0.1:4103 (LISTEN)\np104\ncdynamic\nn127.0.0.1:4999 (LISTEN)\n'
  ps_output="$(printf '  101 /opt/homebrew/bin/node %s/bin/alpha --port 4101\n  102 %s/.local/share/uv/tools/alpha/bin/python -m alpha.cli --port 4102\n  103 /usr/bin/foreign --port 4103\n  104 /usr/bin/dynamic --port 4999\n' "$TEST_HOME" "$TEST_HOME")"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" RIG_TEST_PS_OUTPUT="$ps_output" \
    RIG_PROGRESS=always "$RIG" status --unmanaged
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tpresent\tlistening:loopback;owner:alpha'
  output_has_table_row $'on-demand-api\t4102\ttcp\ton-demand\ttool:alpha\tdrifted\tscope:all-interfaces;expected:loopback'
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tconflicting\towner:foreign;expected:alpha'
  [[ "$output" == *'port observation finished completed=4/4 succeeded=4 skipped=0 failed=0'* ]] || false
  output_has_table_row $'free-allocation\t4104\ttcp\tallocated\ttool:alpha\tpresent\tavailable:allocated'
  output_has_table_row $'4999\ttcp\tloopback\tunmanaged\towner:dynamic;pid:104'
  [ "$(wc -l <"$PORT_LSOF_LOG")" -eq 1 ]
  [[ "$(<"$PORT_LSOF_LOG")" == *'-nP -iTCP -sTCP:LISTEN -Fpcn'* ]] || false
  [ "$(wc -l <"$PORT_PS_LOG")" -eq 1 ]
  [ "$(<"$PORT_PS_LOG")" = '-axo pid=,command=' ]
}

@test "an interpreter entry point matches its owner tool's module and nothing else" {
  write_port_fixture
  listener_output=$'p101\ncPython\nn127.0.0.1:4101 (LISTEN)\np103\ncPython\nn127.0.0.1:4103 (LISTEN)\n'
  ps_output=$'  101 /opt/homebrew/Frameworks/Python.framework/Versions/3.13/Resources/Python.app/Contents/MacOS/Python -m alpha.proxy --port 4101\n  103 /opt/homebrew/bin/python3 -m alphabet --port 4103\n'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" RIG_TEST_PS_OUTPUT="$ps_output" \
    "$RIG" status
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tpresent\tlistening:loopback;owner:alpha' || {
    printf '%s\n' "$output" >&3; false; }
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tconflicting\towner:Python;expected:alpha'

  run bash -c '
    . "$1"
    rig_owner_matches_listener "/usr/bin/python3 -m headroom_ai" Python headroom-ai headroom-ai "headroom headroom_ai" || exit 1
    rig_owner_matches_listener "/usr/bin/python3 -m headroom" Python headroom-ai headroom-ai "headroom headroom_ai" || exit 2
    ! rig_owner_matches_listener "/usr/bin/python3 -m headroomx.cli" Python headroom-ai headroom-ai "headroom headroom_ai" || exit 3
    ! rig_owner_matches_listener "/usr/bin/python3 -m pip install headroom" Python headroom-ai headroom-ai "" || exit 4
  ' _ "$RIG"
  [ "$status" -eq 0 ] || { printf "%s\n" "$output" >&3; false; }
}

@test "a capitalised application executable matches its lower-case owner and a different one still conflicts" {
  write_port_fixture
  listener_output=$'p101\ncAlpha\nn127.0.0.1:4101 (LISTEN)\np103\ncAlphabet\nn127.0.0.1:4103 (LISTEN)\n'
  ps_output=$'  101 /Applications/Alpha.app/Contents/MacOS/Alpha\n  103 /Applications/Alphabet.app/Contents/MacOS/Alphabet --serve\n'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" RIG_TEST_PS_OUTPUT="$ps_output" \
    "$RIG" status
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tpresent\tlistening:loopback;owner:alpha' || {
    printf '%s\n' "$output" >&3; false; }
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tconflicting\towner:Alphabet;expected:alpha'

  run bash -c '
    . "$1"
    rig_owner_matches_listener "/Applications/Orca.app/Contents/MacOS/Orca" Orca orca orca "orca" || exit 1
    rig_owner_matches_listener "" Orca orca orca "orca" || exit 2
    ! rig_owner_matches_listener "/Applications/Orcas.app/Contents/MacOS/Orcas" Orcas orca orca "orca" || exit 3
    ! rig_owner_matches_listener "" Orcas orca orca "orca" || exit 4
  ' _ "$RIG"
  [ "$status" -eq 0 ] || { printf "%s\n" "$output" >&3; false; }
}

@test "one process on both stacks of a port is a single unmanaged listener" {
  write_port_fixture
  listener_output=$'p104\ncdynamic\nn127.0.0.1:4999 (LISTEN)\np104\ncdynamic\nn[::1]:4999 (LISTEN)\np105\ncsibling\nn*:5001 (LISTEN)\np105\ncsibling\nn[::]:5001 (LISTEN)\np105\ncsibling\nn*:5002 (LISTEN)\n'
  ps_output=$'  104 /usr/bin/dynamic --port 4999\n  105 /usr/bin/sibling\n'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" RIG_TEST_PS_OUTPUT="$ps_output" \
    "$RIG" status --unmanaged
  output_has_table_row $'4999\ttcp\tloopback\tunmanaged\towner:dynamic;pid:104'
  output_has_table_row $'5001\ttcp\tall-interfaces\tunmanaged\towner:sibling;pid:105'
  output_has_table_row $'5002\ttcp\tall-interfaces\tunmanaged\towner:sibling;pid:105'
  [[ "$output" == *'Unmanaged listeners: 3'* ]] || false
}

@test "an unreadable listener command line reports unverified ownership rather than a conflict" {
  write_port_fixture
  listener_output=$'p201\ncmystery\nn127.0.0.1:4101 (LISTEN)\np203\ncghost\nn127.0.0.1:4103 (LISTEN)\n'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" RIG_TEST_PS_OUTPUT='' \
    "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tunknown\towner-unavailable'
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tpresent\toccupied:owner-unverified'
  [[ "$output" != *conflicting* ]] || false
}

@test "a conflicting port names the foreign listener whichever order it is observed" {
  write_port_fixture
  ps_output="$(printf '  203 /usr/bin/foreign --port 4103\n')"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT=$'p203\ncforeign\nn127.0.0.1:4103 (LISTEN)\np204\ncghost\nn127.0.0.1:4103 (LISTEN)\n' \
    RIG_TEST_PS_OUTPUT="$ps_output" "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tconflicting\towner:foreign;expected:alpha'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT=$'p204\ncghost\nn127.0.0.1:4103 (LISTEN)\np203\ncforeign\nn127.0.0.1:4103 (LISTEN)\n' \
    RIG_TEST_PS_OUTPUT="$ps_output" "$RIG" status

  [ "$status" -eq 1 ]
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tconflicting\towner:foreign;expected:alpha'
}

@test "listener observation finds lsof in its system directory when PATH stops at /bin" {
  write_port_fixture
  local fallback_dir listener_output minimal_path tool name
  fallback_dir=$BATS_TEST_TMPDIR/fallback-sbin-$BATS_TEST_NUMBER
  mkdir -p "$fallback_dir"
  # /usr/bin:/bin without lsof: Linux ships lsof in /usr/bin, macOS in /usr/sbin.
  minimal_path=$BATS_TEST_TMPDIR/minimal-path-$BATS_TEST_NUMBER
  mkdir -p "$minimal_path"
  for tool in /usr/bin/* /bin/*; do
    name=${tool##*/}
    [ "$name" = lsof ] || [ -L "$minimal_path/$name" ] || ln -s "$tool" "$minimal_path/$name"
  done
  cp "$PORT_LSOF" "$fallback_dir/lsof"
  listener_output=$'p101\ncalpha\nn127.0.0.1:4101 (LISTEN)\n'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos PATH="$minimal_path" \
    RIG_LSOF_COMMAND= RIG_NATIVE_TOOL_DIRS="$fallback_dir" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tpresent\tlistening:loopback;owner:alpha'
  grep -q -- '-nP -iTCP -sTCP:LISTEN -Fpcn' "$PORT_LSOF_LOG" || false

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos PATH="$minimal_path" \
    RIG_LSOF_COMMAND= RIG_NATIVE_TOOL_DIRS="$BATS_TEST_TMPDIR/no-such-sbin" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tunavailable\tlsof-missing'
  [[ "$output" != *'listener-observation-unavailable'* ]] || false
}

@test "port absence and unavailable observation preserve mode and platform semantics" {
  write_port_fixture

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tmissing\tnot-listening'
  output_has_table_row $'on-demand-api\t4102\ttcp\ton-demand\ttool:alpha\tpresent\tavailable:on-demand'
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tpresent\tavailable:allocated'

  listener_output=$'p101\nn[::1]:4101 (LISTEN)\np103\nn127.0.0.1:4103 (LISTEN)\np104\ncalpha\nn127.0.0.1:4104 (LISTEN)\n'
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tunknown\towner-unavailable'
  output_has_table_row $'allocated-api\t4103\ttcp\tallocated\ttool:alpha\tpresent\toccupied:owner-unverified'
  output_has_table_row $'free-allocation\t4104\ttcp\tallocated\ttool:alpha\tdrifted\tscope:loopback;expected:all-interfaces'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" RIG_TEST_LSOF_EXIT=7 "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tunavailable\tlistener-observation-unavailable'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT=$'p1\ncalpha\nngarbage\n' "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tunavailable\tlistener-observation-unavailable'

  rm -f "$PORT_LSOF_LOG"
  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=linux \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'required-api\t4101\ttcp\trequired\ttool:alpha\tunavailable\tunsupported-platform'
  [ ! -e "$PORT_LSOF_LOG" ]
}

@test "doctor synthesizes private port findings without socket mutation" {
  write_port_fixture
  listener_output=$'p101\ncalpha\nn127.0.0.1:4101 (LISTEN)\np102\ncforeign\nn127.0.0.1:4103 (LISTEN)\n'
  ps_output=$'  101 /usr/bin/alpha --port 4101\n  102 /usr/bin/foreign --port 4103\n'

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    RIG_TEST_LSOF_OUTPUT="$listener_output" RIG_TEST_PS_OUTPUT="$ps_output" "$RIG" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *'Port findings:'* ]] || false
  [[ "$output" == *'port.allocated-api: conflicting (owner:foreign;expected:alpha); owner=tool:alpha; action=stop-or-reconfigure-occupant'* ]] || false
  [[ "$output" != *'port.on-demand-api:'* ]] || false
  [ "$(wc -l <"$PORT_LSOF_LOG")" -eq 1 ]
}

@test "ports never enter public data or mutating plans" {
  write_port_fixture
  output_dir=$BATS_TEST_TMPDIR/port-export-$BATS_TEST_NUMBER

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    "$RIG" export --profile public --output "$output_dir"
  [ "$status" -eq 0 ]
  grep -Fq '"id": "alpha"' "$output_dir/rig.json"
  ! grep -Eq 'required-api|4101|private API|tool:alpha|"port"' "$output_dir/rig.json" || false
  [ ! -e "$PORT_LSOF_LOG" ]

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_LSOF_COMMAND="$PORT_LSOF" RIG_TEST_LSOF_LOG="$PORT_LSOF_LOG" \
    "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *'required-api'* ]] || false
  [[ "$output" != *$'4101'* ]] || false
  [ ! -e "$PORT_LSOF_LOG" ]
}

@test "artifact comparison expands only supported leading home prefixes" {
  write_inventory_config
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    '[ "$1" = rig-provider-v1 ] || exit 64' \
    'case "$2" in' \
    '  observe) printf "present\n" ;;' \
    '  inventory)' \
    '    printf "%s\n" "$HOME/bin/home-tool" "$HOME/bin/tilde-tool"' \
    '    printf "%s\n" "/opt/rig/absolute-tool"' \
    '    printf "%s\n" "prefix-$HOME/bin/embedded" "$HOME/bin/other"' \
    '    ;;' \
    '  *) exit 65 ;;' \
    'esac' >"$INVENTORY_PROVIDER"
  chmod +x "$INVENTORY_PROVIDER"
  sed 's|^platforms = \["any"\]$|platforms = ["any"]\
artifacts = ["$HOME/bin/home-tool", "~/bin/tilde-tool", "/opt/rig/absolute-tool", "prefix-$HOME/bin/embedded", "$TOOLS_HOME/bin/other"]|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/artifacts.toml"
  mv "$CONFIG_HOME/artifacts.toml" "$CONFIG_HOME/rig.toml"

  run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    "$RIG" status --unmanaged

  [ "$status" -eq 1 ]
  [[ "$output" == *'/bin/embedded'* ]] || false
  [[ "$output" == *'/bin/other'* ]] || false
  [[ "$output" == *'Unmanaged: 2'* ]] || false
}

@test "outcome line names the result and the status that reports it" {
  local outcome_file

  write_orchestration_config
  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  printf 'STDERR<%s>\n' "$(cat "$outcome_file")"
  [ "$status" -eq 0 ]
  [[ "$(tail -n 1 "$outcome_file")" == 'rig: status healthy: status 0 (present='* ]] || false
  [[ "$output" != *'rig: status healthy'* ]] || false
}

@test "outcome line stays silent under never and away from a terminal" {
  local outcome_file

  write_orchestration_config
  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=never RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  [ ! -s "$outcome_file" ]

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  [ "$status" -eq 0 ]
  [ ! -s "$outcome_file" ]
}

@test "a rejection is named once and never restated as an outcome" {
  local outcome_file

  write_orchestration_config
  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status --profile absent

  printf 'STDERR<%s>\n' "$(cat "$outcome_file")"
  [ "$status" -eq 2 ]
  grep -F 'rig: error:' "$outcome_file" >/dev/null
  ! grep -F 'status 2' "$outcome_file" >/dev/null || false
  ! grep -E '^rig: status (succeeded|healthy|unhealthy|incomplete|failed):' "$outcome_file" >/dev/null || false
}

@test "every current command stays inside the closed outcome vocabulary" {
  run env RIG_OUTCOME=always bash -c '
    source "$1"
    for command in init show status capture apply upgrade doctor export; do
      RIG_OUTCOME_RESULT=
      RIG_OUTCOME_DETAIL=
      rig_outcome_report "$command" 0
      rig_outcome_report "$command" 1
      rig_outcome_report "$command" 7
    done
  ' _ "$RIG"
  [ "$status" -eq 0 ]
  for line in "${lines[@]}"; do
    [[ "$line" =~ ^rig:\ [a-z]+\ (succeeded|incomplete|failed|healthy|unhealthy):\ status\ [017]$ ]] || false
  done
}

@test "observation and lifecycle outcomes retain a detail clause" {
  local command outcome

  write_orchestration_config
  for command in status doctor apply upgrade; do
    case "$command" in
      apply|upgrade) set -- "$command" --dry-run ;;
      *) set -- "$command" ;;
    esac
    run env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
      RIG_OUTCOME=always RIG_PROGRESS=never RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" "$@"
    [ "$status" -eq 0 ] || false
    outcome=${output##*$'\n'}
    [[ "$outcome" == "rig: $command "*": status 0 ("*")" ]] || false
  done
}

@test "outcome line leaves the JSON payload alone" {
  local outcome_file

  write_orchestration_config
  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status --format json

  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ "${lines[0]}" == '{'* ]] || false
  [[ "$(tail -n 1 "$outcome_file")" == 'rig: status healthy: status 0 ('* ]] || false
}

@test "outcome line reports an unhealthy observation with its count" {
  local outcome_file

  write_orchestration_config
  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "empty"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/unhealthy.toml"
  mv "$CONFIG_HOME/unhealthy.toml" "$CONFIG_HOME/rig.toml"
  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" status

  printf 'STDERR<%s>\n' "$(cat "$outcome_file")"
  [ "$status" -eq 1 ]
  [[ "$(tail -n 1 "$outcome_file")" == 'rig: status unhealthy: status 1 (unhealthy='* ]] || false
}

@test "outcome line separates a complete apply from an incomplete one" {
  local outcome_file

  write_orchestration_config
  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  printf 'STDERR<%s>\n' "$(cat "$outcome_file")"
  [ "$status" -eq 0 ]
  [[ "$(tail -n 1 "$outcome_file")" == 'rig: apply succeeded: status 0 (planned='* ]] || false

  sed '/\[tool.base\]/,/\[tool.independent\]/ s/install.locator = "present"/install.locator = "fail"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/failure.toml"
  mv "$CONFIG_HOME/failure.toml" "$CONFIG_HOME/rig.toml"

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
    RIG_OUTCOME=always RIG_TEST_LOG="$ORCHESTRATION_LOG" "$RIG" apply

  printf 'STDERR<%s>\n' "$(cat "$outcome_file")"
  [ "$status" -eq 1 ]
  [[ "$(tail -n 1 "$outcome_file")" == \
    'rig: apply incomplete: status 1 (planned=3 completed=1 failed=1 skipped=2)' ]] || false
}

@test "retired public actions preserve provider state and do not emit outcomes" {
  write_operation_config
  outcome_file=$BATS_TEST_TMPDIR/outcome-retired-$BATS_TEST_NUMBER
  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_PLATFORM=macos \
      RIG_OPERATION_LOG="$OPERATION_LOG" RIG_OUTCOME=always "$RIG" run runner audit
  [ "$status" -eq 2 ]
  [ "$(head -n 1 "$outcome_file")" = 'rig: error: unknown command: run' ] || false
  [ ! -e "$OPERATION_LOG" ]
  [[ "$(tail -n 1 "$outcome_file")" != 'rig: run failed:'* ]] || false
}

@test "help completion and version carry no outcome line" {
  local outcome_file

  outcome_file=$BATS_TEST_TMPDIR/outcome-$BATS_TEST_NUMBER

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_OUTCOME=always "$RIG" --version

  [ "$status" -eq 0 ]
  [ ! -s "$outcome_file" ]

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_OUTCOME=always "$RIG" completion zsh

  [ "$status" -eq 0 ]
  [ ! -s "$outcome_file" ]

  run bash -c 'outcome_file=$1; shift; "$@" 2>"$outcome_file"' _ "$outcome_file" \
    env HOME="$TEST_HOME" RIG_CONFIG_HOME="$CONFIG_HOME" RIG_OUTCOME=always "$RIG" help

  [ "$status" -eq 0 ]
  [ ! -s "$outcome_file" ]
}

@test "isolation contains sudo and handler adapters before any invocation" {
  case "$RIG_SUDO" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  case "$RIG_OSASCRIPT" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  run "$RIG_SUDO" -n -- fixture
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_SUDO.log")" = '-n -- fixture' ]
  run "$RIG_OSASCRIPT" -l JavaScript -e fixture
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_OSASCRIPT.log")" = '-l JavaScript -e fixture' ]
}

@test "isolation contains the firewall adapter before any invocation" {
  case "$RIG_SYSTEM_ROOT" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  case "$RIG_PFCTL" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  case "$RIG_NETSTAT_COMMAND" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  run "$RIG_PFCTL" -s rules
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_PFCTL.log")" = '-s rules' ]
  run "$RIG_NETSTAT_COMMAND" -an
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_NETSTAT_COMMAND.log")" = '-an' ]
  case "$RIG_IFCONFIG_COMMAND" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  run "$RIG_IFCONFIG_COMMAND" -a
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_IFCONFIG_COMMAND.log")" = '-a' ]
  case "$RIG_NFT" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  case "$RIG_SYSTEMCTL" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  case "$RIG_SS_COMMAND" in "$BATS_TEST_TMPDIR"/*) ;; *) false ;; esac || false
  run "$RIG_NFT" list ruleset
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_NFT.log")" = 'list ruleset' ]
  run "$RIG_SYSTEMCTL" daemon-reload
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_SYSTEMCTL.log")" = 'daemon-reload' ]
  run "$RIG_SS_COMMAND" -Hltun
  [ "$status" -eq 1 ]
  [ "$(cat "$RIG_SS_COMMAND.log")" = '-Hltun' ]
}
