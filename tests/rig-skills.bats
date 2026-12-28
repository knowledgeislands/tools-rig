#!/usr/bin/env bats

setup() {
  source "$BATS_TEST_DIRNAME/helpers/isolate.bash"
  rig_test_isolate
  RIG=$BATS_TEST_DIRNAME/../bin/rig
  CONFIG_HOME=$BATS_TEST_TMPDIR/config-$BATS_TEST_NUMBER
  TEST_HOME=$BATS_TEST_TMPDIR/home-$BATS_TEST_NUMBER
  BIN=$BATS_TEST_TMPDIR/bin-$BATS_TEST_NUMBER
  SKILLS_LOG=$BATS_TEST_TMPDIR/skills-log-$BATS_TEST_NUMBER
  SKILLS_JSON=$BATS_TEST_TMPDIR/skills-json-$BATS_TEST_NUMBER
  mkdir -p "$CONFIG_HOME/conf.d" "$TEST_HOME/.agents/skills" "$TEST_HOME/.claude/skills" \
    "$TEST_HOME/.codex/skills" "$TEST_HOME/state" "$TEST_HOME/data" "$TEST_HOME/cache" "$BIN"
  printf '%s\n' '[]' >"$SKILLS_JSON"
  printf '%s\n' \
    '#!/usr/bin/env bash' \
    'if [ "${1:-}" = --version ]; then printf "%s\n" "1.7.0"; exit 0; fi' \
    'printf "%s\n" "$*" >>"$RIG_TEST_SKILLS_LOG"' \
    'if [ "${1:-}" = list ]; then cat "$RIG_TEST_SKILLS_JSON"; exit "${RIG_TEST_SKILLS_EXIT:-0}"; fi' \
    'if [ "${1:-}" = update ]; then' \
    '  [ -z "${RIG_TEST_SKILLS_UPDATE_SAYS:-}" ] || printf "%s\n" "$RIG_TEST_SKILLS_UPDATE_SAYS"' \
    '  [ -z "${RIG_TEST_SKILLS_UPDATED_LOCK:-}" ] || cp "$RIG_TEST_SKILLS_UPDATED_LOCK" "$HOME/.agents/.skill-lock.json"' \
    '  exit "${RIG_TEST_SKILLS_UPDATE_EXIT:-0}"' \
    'fi' \
    'exit "${RIG_TEST_SKILLS_EXIT:-0}"' >"$BIN/skills"
  chmod +x "$BIN/skills"
  # The ordering assertions below are portable; launchd is not. A stub keeps the
  # preflight satisfied away from macOS without pretending a resource was applied.
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' >"$BIN/launchctl"
  chmod +x "$BIN/launchctl"
  export RIG_LAUNCHCTL="$BIN/launchctl"
  export HOME="$TEST_HOME"
  export RIG_CONFIG_HOME="$CONFIG_HOME"
  export RIG_STATE_HOME="$TEST_HOME/state"
  export RIG_DATA_HOME="$TEST_HOME/data"
  export RIG_CACHE_HOME="$TEST_HOME/cache"
  export RIG_PLATFORM=macos
  export RIG_TEST_SKILLS_LOG="$SKILLS_LOG"
  export RIG_TEST_SKILLS_JSON="$SKILLS_JSON"
  export PATH="$BIN:$PATH"
}

output_has_table_row() {
  local expected

  expected=$1
  printf '%s\n' "$output" | awk -v expected="$expected" '
    { gsub(/  +/, "\t"); if ($0 == expected) found = 1 }
    END { exit !found }
  '
}

write_skill_config() {
  printf '%s\n' \
    '[rig]' \
    'schema = 1' \
    'default-profile = "default"' \
    '[category.core]' \
    'name = "Core"' \
    'purpose = "Core tools"' \
    '[tool.skills-cli]' \
    'name = "Skills CLI"' \
    'category = "core"' \
    'purpose = "Manage global agent skills"' \
    'rationale = "Keeps native skill state authoritative"' \
    'platforms = ["any"]' \
    'profiles = []' \
    '[skill.caveman]' \
    'name = "Caveman"' \
    'purpose = "Compress communication"' \
    'rationale = "Reduces token use when requested"' \
    'authority = "skills-cli"' \
    'source = "JuliusBrussee/caveman"' \
    'trust = "reviewed"' \
    'platforms = ["macos"]' \
    'runtimes = ["claude-code", "codex"]' \
    'profiles = ["default", "public"]' \
    'public-source = "https://github.com/JuliusBrussee/caveman"' \
    '[profile.default]' \
    'name = "Default"' \
    'purpose = "Everyday setup"' \
    '[profile.public]' \
    'name = "Public"' \
    'purpose = "Public view"' \
    'kind = "view"' \
    >"$CONFIG_HOME/rig.toml"
}

@test "skills are selected queried explained counted without native invocation" {
  write_skill_config
  run "$RIG" show
  [ "$status" -eq 0 ]
  [[ "$output" == *'Skills: 1'* ]] || false
  rig_test_report_contains "$output" $'caveman\tCaveman\tskills-cli\tclaude-code, codex' || false
  [ ! -e "$SKILLS_LOG" ]

  run "$RIG" show skill:caveman
  [ "$status" -eq 0 ]
  [[ "$output" == *'Authority: skills-cli'* ]] || false
  [[ "$output" == *'Profiles: default, public'* ]] || false
  [[ "$output" == *'Public source: https://github.com/JuliusBrussee/caveman'* ]] || false
  [ ! -e "$SKILLS_LOG" ]

  run bash -c 'source "$1"; rig_load_config && rig_doctor_diagnostics 1 text' _ "$RIG"
  [ "$status" -eq 0 ]
  [[ "$output" == *'Skills: 1'* ]] || false
}

@test "skill schema rejects unsafe authority trust and mixed profile models" {
  write_skill_config
  sed 's/trust = "reviewed"/trust = "authority-owned"/' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
  mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
  run "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"requires trust 'reviewed'"* ]] || false

  write_skill_config
  printf '%s\n' 'skills = ["caveman"]' >>"$CONFIG_HOME/rig.toml"
  run "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *'cannot mix central profile members with item profiles'* ]] || false
}

@test "Skills CLI observation verifies source and runtimes and handles unavailable inventory" {
  write_skill_config
  printf '%s\n' '[{"name":"caveman","scope":"global","source":"JuliusBrussee/caveman","agents":["Claude Code","Codex"]}]' >"$SKILLS_JSON"
  run "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'caveman\tskills-cli\tpresent\tverified-source-and-runtimes'

  printf '%s\n' '{not-json' >"$SKILLS_JSON"
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\tmalformed-json'

  export RIG_TEST_SKILLS_EXIT=7
  printf '%s\n' '[]' >"$SKILLS_JSON"
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\texit:7'

  unset RIG_TEST_SKILLS_EXIT
  rm "$BIN/skills"
  printf '%s\n' '[provider.skills-cli]' "executable = \"$BIN/skills\"" >>"$CONFIG_HOME/rig.toml"
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\texecutable-unavailable'
}

@test "KI authority is reported unavailable and never invoked" {
  write_skill_config
  sed \
    -e 's/authority = "skills-cli"/authority = "ki"/' \
    -e 's#source = "JuliusBrussee/caveman"#source = "knowledgeislands/ki-agent-backpack:caveman"#' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/ki.toml"
  mv "$CONFIG_HOME/ki.toml" "$CONFIG_HOME/rig.toml"
  printf '%s\n' '#!/usr/bin/env bash' 'printf invoked >"$RIG_TEST_KI_LOG"' >"$BIN/ki"
  chmod +x "$BIN/ki"
  export RIG_TEST_KI_LOG=$BATS_TEST_TMPDIR/ki-log

  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tki\tunavailable\tinventory-unavailable'
  [ ! -e "$RIG_TEST_KI_LOG" ]

  run "$RIG" apply --scope skills --dry-run
  [ "$status" -eq 1 ]
  [ ! -e "$RIG_TEST_KI_LOG" ]
}

@test "local authority creates only missing leaf symlinks and refuses collisions" {
  write_skill_config
  source_root=$TEST_HOME/source/caveman
  mkdir -p "$source_root"
  printf '%s\n' '# Caveman' >"$source_root/SKILL.md"
  sed \
    -e 's/authority = "skills-cli"/authority = "local"/' \
    -e "s#source = \"JuliusBrussee/caveman\"#source = \"$source_root\"#" \
    -e '/public-source =/d' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/local.toml"
  mv "$CONFIG_HOME/local.toml" "$CONFIG_HOME/rig.toml"

  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  canonical_source=$(cd "$source_root" && pwd -P)
  [ "$(readlink "$TEST_HOME/.claude/skills/caveman")" = "$canonical_source" ]
  [ "$(readlink "$TEST_HOME/.codex/skills/caveman")" = "$canonical_source" ]

  rm "$TEST_HOME/.claude/skills/caveman"
  printf '%s\n' foreign >"$TEST_HOME/.claude/skills/caveman"
  run "$RIG" apply --scope skills
  [ "$status" -eq 1 ]
  [ "$(cat "$TEST_HOME/.claude/skills/caveman")" = foreign ]
}

@test "apply and update use literal Skills CLI operations without removal" {
  write_skill_config
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  grep -F 'add JuliusBrussee/caveman --global --skill caveman --agent claude-code --agent codex --yes --json' "$SKILLS_LOG"

  : >"$SKILLS_LOG"
  write_lock_entries "$TEST_HOME/.agents/.skill-lock.json" aaaa caveman
  write_lock_entries "$BATS_TEST_TMPDIR/updated-lock.json" bbbb caveman
  RIG_TEST_SKILLS_UPDATED_LOCK=$BATS_TEST_TMPDIR/updated-lock.json run "$RIG" upgrade
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tcompleted\tupgrade' || false
  grep -F 'update caveman --global --yes' "$SKILLS_LOG"
  ! grep -E 'remove|rm|clean' "$SKILLS_LOG" || false
}

@test "a skill the Skills CLI cannot find fails as not installed although it exits 0" {
  write_skill_config
  write_lock_entries "$TEST_HOME/.agents/.skill-lock.json" aaaa other

  # The Skills CLI's own words on sol, with exit status 0.
  RIG_TEST_SKILLS_UPDATE_SAYS='No installed skills found matching: caveman' run "$RIG" upgrade

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tfailed\tnot-installed' || false
  grep -Fq '"reason": "not-installed"' "$TEST_HOME/state/last-upgrade.json"

  rm "$TEST_HOME/.agents/.skill-lock.json"
  RIG_TEST_SKILLS_UPDATE_SAYS='No installed skills found matching: caveman' run "$RIG" upgrade

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tfailed\tnot-installed' || false
}

@test "a skill the Skills CLI leaves unchanged is skipped as current" {
  write_skill_config
  write_lock_entries "$TEST_HOME/.agents/.skill-lock.json" aaaa caveman

  RIG_TEST_SKILLS_UPDATE_SAYS='✓ All global skills are up to date' run "$RIG" upgrade

  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tskipped\tcurrent' || false
  grep -F 'update caveman --global --yes' "$SKILLS_LOG"
  ! grep -Fq '"item": "skill:caveman"' "$TEST_HOME/state/last-upgrade.json" || false
}

@test "a Skills CLI update that exits nonzero fails with its exit status" {
  write_skill_config
  write_lock_entries "$TEST_HOME/.agents/.skill-lock.json" aaaa caveman

  RIG_TEST_SKILLS_UPDATE_EXIT=1 run "$RIG" upgrade

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tfailed\texit:1' || false
}

@test "apply orders tools skills resources and no lifecycle removes deselected skills" {
  write_skill_config
  printf '%s\n' \
    '[service.sample]' \
    'name = "Sample service"' \
    'purpose = "Prove lifecycle ordering"' \
    'rationale = "A resource must follow tools and skills"' \
    'provider = "launchd"' \
    'locator = "example.rig.sample"' \
    'platforms = ["macos"]' \
    'desired-state = "running"' \
    'program = ["/usr/bin/true"]' \
    'profiles = ["default"]' \
    '[profile.minimal]' \
    'name = "Minimal"' \
    'purpose = "Deselected skill proof"' \
    'kind = "complete"' >>"$CONFIG_HOME/rig.toml"

  run "$RIG" apply --dry-run
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'TOOL\tPROVIDER\tRESULT\tDETAIL\tSCOPE\nSKILL\tAUTHORITY\tRESULT\tDETAIL\tSCOPE\nRESOURCE\tKIND\tPROVIDER\tRESULT\tDETAIL\tSCOPE' || false

  : >"$SKILLS_LOG"
  run "$RIG" apply --profile minimal --dry-run
  [ "$status" -eq 0 ]
  run "$RIG" upgrade --profile minimal --dry-run
  [ "$status" -eq 0 ]
  ! grep -E 'remove|uninstall|delete' "$SKILLS_LOG" || false
}

@test "export format two escapes JSON and excludes private skill metadata" {
  run bash -c '. "$1"; rig_json_escape "$2"; printf "\"%s\"\n" "$RIG_VALUE"' \
    _ "$RIG" $'Line one\nÉlan\tcontrol'
  [ "$status" -eq 0 ]
  run python3 -c 'import json, sys; assert json.loads(sys.argv[1]) == "Line one\nÉlan\tcontrol"' "$output"
  [ "$status" -eq 0 ]

  write_skill_config
  sed \
    -e 's/name = "Caveman"/name = "Caveman \\"compact\\" \\\\ mode"/' \
    -e 's/rationale = "Reduces token use when requested"/rationale = "Élan with control"/' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/escaped.toml"
  mv "$CONFIG_HOME/escaped.toml" "$CONFIG_HOME/rig.toml"
  export_dir=$BATS_TEST_TMPDIR/escaped-export
  run "$RIG" export --profile public --output "$export_dir"
  [ "$status" -eq 0 ]
  run python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    data = json.load(source)
skill = data["profile"]["skills"][0]
assert skill["name"] == "Caveman \"compact\" \\ mode"
assert skill["purpose"] == "Compress communication"
assert skill["rationale"] == "Élan with control"
assert set(skill) == {"id", "name", "purpose", "rationale", "source"}
' "$export_dir/rig.json"
  [ "$status" -eq 0 ]
  ! grep -E 'skills-cli|claude-code|codex|\.agents|paths?|roots?|runtime|locks?|argv|state|unmanaged|1675' "$export_dir/rig.json" || false
}

@test "export format two emits reviewed opt-in metadata and deterministic empty skills" {
  write_skill_config
  export_dir=$BATS_TEST_TMPDIR/export
  run "$RIG" export --profile public --output "$export_dir"
  [ "$status" -eq 0 ]
  run python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    data = json.load(source)
assert data["format"] == "rig-publication"
assert data["version"] == 1
assert data["profile"]["skills"] == [{
    "id": "caveman",
    "name": "Caveman",
    "purpose": "Compress communication",
    "rationale": "Reduces token use when requested",
    "source": "https://github.com/JuliusBrussee/caveman",
}]
' "$export_dir/rig.json"
  [ "$status" -eq 0 ]
  ! grep -E 'skills-cli|claude-code|codex|\.agents|\.local/state|runtime|lock|argv|observ' "$export_dir/rig.json" || false

  sed '/profiles = \["default", "public"\]/d' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/private.toml"
  mv "$CONFIG_HOME/private.toml" "$CONFIG_HOME/rig.toml"
  run "$RIG" export --profile public --output "$export_dir"
  [ "$status" -eq 0 ]
  run python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as source:
    data = json.load(source)
assert data["profile"]["skills"] == []
' "$export_dir/rig.json"
  [ "$status" -eq 0 ]
}

@test "update reports an unavailable Skills CLI skill without blocking other work" {
  write_skill_config
  printf '%s\n' '[provider.skills-cli]' "executable = \"$BIN/absent-skills\"" >>"$CONFIG_HOME/rig.toml"

  run "$RIG" upgrade

  [ "$status" -eq 1 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tunavailable\texecutable-unavailable' || false
  [[ "$output" == *'unavailable=1'* ]] || false
  [ ! -s "$SKILLS_LOG" ]
}

pin_caveman() {
  sed 's#^source = "JuliusBrussee/caveman"$#&\nversion = "v3.2.0"#' "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/pinned.toml"
  mv "$CONFIG_HOME/pinned.toml" "$CONFIG_HOME/rig.toml"
}

present_caveman() {
  printf '%s\n' '[{"name":"caveman","scope":"global","source":"JuliusBrussee/caveman","agents":["Claude Code","Codex"]}]' >"$SKILLS_JSON"
}

# The Skills CLI's global lock: `ref` is written only when an install named one.
write_skills_lock() {
  local ref_line

  ref_line=
  [ -z "${1:-}" ] || ref_line="      \"ref\": \"$1\","
  mkdir -p "$TEST_HOME/.agents"
  printf '%s\n' '{' '  "version": 3,' '  "skills": {' '    "caveman": {' \
    '      "source": "JuliusBrussee/caveman",' '      "sourceType": "github",' \
    '      "sourceUrl": "https://github.com/JuliusBrussee/caveman.git",' \
    ${ref_line:+"$ref_line"} \
    '      "commit": "47c61be2d10a354f0c5cbe2b90959d24c06b16c6",' \
    '      "skillPath": "skills/caveman/SKILL.md"' '    }' '  },' \
    '  "dismissed": {"caveman": {"ref": "decoy"}}' '}' >"$TEST_HOME/.agents/.skill-lock.json"
}

# A Skills CLI global lock at FILE whose named skills all carry folder HASH.
write_lock_entries() {
  local file=$1 hash=$2 name separator=
  shift 2
  mkdir -p "${file%/*}"
  {
    printf '%s\n' '{' '  "version": 3,' '  "skills": {'
    for name in "$@"; do
      printf '%s    "%s": {"source": "fixture/%s", "sourceType": "github", "skillFolderHash": "%s"}' \
        "$separator" "$name" "$name" "$hash"
      separator=$',\n'
    done
    printf '\n%s\n' '  },' '  "dismissed": {}' '}'
  } >"$file"
}

@test "skill version validates only as a release version or full commit on skills-cli without a source suffix" {
  write_skill_config
  pin_caveman
  run "$RIG" show skill:caveman
  [ "$status" -eq 0 ]
  [[ "$output" == *$'Source: JuliusBrussee/caveman\nSource skill: caveman\nVersion: v3.2.0'* ]] || false

  write_skill_config
  run "$RIG" show skill:caveman
  [ "$status" -eq 0 ]
  [[ "$output" == *'Version: -'* ]] || false

  # A branch moves, so only the Skills CLI's version and full-commit shapes pin.
  for good in '3.2' 'v3.2.0' 'v3.2.0-rc.1+build.5' '47c61be2d10a354f0c5cbe2b90959d24c06b16c6' \
    '47C61BE2D10A354F0C5CBE2B90959D24C06B16C6'; do
    write_skill_config
    sed "s|^source = \"JuliusBrussee/caveman\"\$|&\nversion = \"$good\"|" "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/good.toml"
    mv "$CONFIG_HOME/good.toml" "$CONFIG_HOME/rig.toml"
    run "$RIG" show skill:caveman
    [ "$status" -eq 0 ]
    [[ "$output" == *"Version: $good"* ]] || false
  done

  for bad in 'main' 'release-2026' 'stable' 'v3' '3' 'v3.x' '47c61be' 'v1..2' 'v1 2' '-v1.2' 'v1.2#3' 'v1.2@3' \
    'refs/tags/v1.2.0' '47c61be2d10a354f0c5cbe2b90959d24c06b16c6a'; do
    write_skill_config
    sed "s|^source = \"JuliusBrussee/caveman\"\$|&\nversion = \"$bad\"|" "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/bad.toml"
    mv "$CONFIG_HOME/bad.toml" "$CONFIG_HOME/rig.toml"
    run "$RIG" show
    [ "$status" -eq 2 ]
    [[ "$output" == *"has invalid version '$bad'; pin a release version such as 'v1.2.3' or a full 40-character commit SHA, never a branch"* ]] || false
  done

  write_skill_config
  source_root=$TEST_HOME/source/caveman
  mkdir -p "$source_root"
  sed \
    -e 's/authority = "skills-cli"/authority = "local"/' \
    -e "s#source = \"JuliusBrussee/caveman\"#source = \"$source_root\"\\nversion = \"v1\"#" \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/local.toml"
  mv "$CONFIG_HOME/local.toml" "$CONFIG_HOME/rig.toml"
  run "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"field 'version' is supported only for authority 'skills-cli'"* ]] || false

  # A version-shaped '@' or '#' suffix is the pin; anything else would be a branch or,
  # for '@', the Skills CLI's skill filter, so Rig refuses it and names both fields.
  for suffixed in 'JuliusBrussee/caveman@main' 'JuliusBrussee/caveman@caveman' 'JuliusBrussee/caveman#main' \
    'JuliusBrussee/caveman#v3.2.0@caveman' 'JuliusBrussee/caveman#' 'https://github.com/JuliusBrussee/caveman.git#v3'; do
    write_skill_config
    sed "s|^source = \"JuliusBrussee/caveman\"\$|source = \"$suffixed\"|" "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/suffix.toml"
    mv "$CONFIG_HOME/suffix.toml" "$CONFIG_HOME/rig.toml"
    run "$RIG" show
    [ "$status" -eq 2 ]
    [[ "$output" == *"is not a release version or full commit SHA; 'version' takes a release version such as 'v1.2.3' or a full 40-character commit SHA, and 'source-skill' picks a skill"* ]] || false
  done

  write_skill_config
  sed 's|^source = "JuliusBrussee/caveman"$|source = "JuliusBrussee/caveman/skills@v3.2.0"|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/suffix.toml"
  mv "$CONFIG_HOME/suffix.toml" "$CONFIG_HOME/rig.toml"
  run "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"an '@' suffix is accepted only on an 'owner/repo' source"* ]] || false

  write_skill_config
  sed 's|^source = "JuliusBrussee/caveman"$|source = "JuliusBrussee/caveman@v3.2.0"\nversion = "v3.1.0"|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/suffix.toml"
  mv "$CONFIG_HOME/suffix.toml" "$CONFIG_HOME/rig.toml"
  run "$RIG" show
  [ "$status" -eq 2 ]
  [[ "$output" == *"source suffix '@v3.2.0' disagrees with version 'v3.1.0'; declare the version once or make them match"* ]] || false

  for agreeing in 'JuliusBrussee/caveman@v3.2.0' 'JuliusBrussee/caveman#v3.2.0'; do
    write_skill_config
    sed "s|^source = \"JuliusBrussee/caveman\"\$|source = \"$agreeing\"\nversion = \"v3.2.0\"|" \
      "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/suffix.toml"
    mv "$CONFIG_HOME/suffix.toml" "$CONFIG_HOME/rig.toml"
    run "$RIG" show skill:caveman
    [ "$status" -eq 0 ]
    [[ "$output" == *$'Source: JuliusBrussee/caveman\nSource skill: caveman\nVersion: v3.2.0'* ]] || false
  done

  write_skill_config
  sed 's#^source = "JuliusBrussee/caveman"$#source = "git@github.com:JuliusBrussee/caveman.git"#' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/ssh.toml"
  mv "$CONFIG_HOME/ssh.toml" "$CONFIG_HOME/rig.toml"
  run "$RIG" show
  [ "$status" -eq 0 ]
}

@test "apply installs a pinned skill through the CLI ref form and leaves it alone at its pin" {
  write_skill_config
  pin_caveman
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  grep -F 'add JuliusBrussee/caveman#v3.2.0 --global --skill caveman --agent claude-code --agent codex --yes --json' "$SKILLS_LOG"

  present_caveman
  write_skills_lock v3.2.0
  run "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'caveman\tskills-cli\tpresent\tverified-pin:v3.2.0'

  : >"$SKILLS_LOG"
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  ! grep -F 'add ' "$SKILLS_LOG" || false
}

@test "an unpinned present skill is not reinstalled by apply" {
  write_skill_config
  present_caveman
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  ! grep -F 'add ' "$SKILLS_LOG" || false
}

@test "a pinned skill at another ref is drifted with a reinstall finding" {
  write_skill_config
  pin_caveman
  present_caveman
  write_skills_lock v3.1.0
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tdrifted\tversion-mismatch:installed=v3.1.0'

  run "$RIG" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *'skill.caveman: drifted (version-mismatch:installed=v3.1.0); owner=skills-cli; action=reinstall-declared-version-with-rig-apply'* ]] || false

  write_skills_lock
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tdrifted\tversion-mismatch:installed=-'

  : >"$SKILLS_LOG"
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  grep -F 'add JuliusBrussee/caveman#v3.2.0 --global --skill caveman' "$SKILLS_LOG"
}

@test "an unpinned skill still locked at a ref is drifted and one with no lock is unchanged" {
  write_skill_config
  present_caveman
  write_skills_lock v3.2.0
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tdrifted\tversion-mismatch:installed=v3.2.0'

  : >"$SKILLS_LOG"
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  grep -F 'add JuliusBrussee/caveman --global --skill caveman' "$SKILLS_LOG"

  rm "$TEST_HOME/.agents/.skill-lock.json"
  run "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'caveman\tskills-cli\tpresent\tverified-source-and-runtimes'
}

@test "a pinned skill whose lock cannot be read is unavailable rather than guessed" {
  write_skill_config
  pin_caveman
  present_caveman
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\tpin-unverifiable:lock-missing'

  mkdir -p "$TEST_HOME/.agents"
  printf '%s\n' '{"version": 3, "skills": {' >"$TEST_HOME/.agents/.skill-lock.json"
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\tpin-unverifiable:lock-malformed'

  printf '%s\n' '{"version": 2, "skills": {}}' >"$TEST_HOME/.agents/.skill-lock.json"
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\tpin-unverifiable:lock-unsupported'

  printf '%s\n' '{"version": 3, "skills": {"other": {"ref": "v3.2.0"}}}' >"$TEST_HOME/.agents/.skill-lock.json"
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\tpin-unverifiable:lock-entry-missing'

  rm "$TEST_HOME/.agents/.skill-lock.json"
  export XDG_STATE_HOME=$TEST_HOME/xdg-state
  write_skills_lock v3.2.0
  run "$RIG" status
  [ "$status" -eq 1 ]
  output_has_table_row $'caveman\tskills-cli\tunavailable\tpin-unverifiable:lock-missing'
  mkdir -p "$XDG_STATE_HOME/skills"
  mv "$TEST_HOME/.agents/.skill-lock.json" "$XDG_STATE_HOME/skills/.skill-lock.json"
  run "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'caveman\tskills-cli\tpresent\tverified-pin:v3.2.0'
}

@test "upgrade leaves a pinned skill at its pin and still updates an unpinned one" {
  write_skill_config
  pin_caveman
  printf '%s\n' \
    '[skill.archify]' \
    'name = "Archify"' \
    'purpose = "Draw diagrams"' \
    'rationale = "Keeps diagrams consistent"' \
    'authority = "skills-cli"' \
    'source = "tt-a1i/archify"' \
    'trust = "reviewed"' \
    'platforms = ["macos"]' \
    'runtimes = ["claude-code"]' \
    'profiles = ["default"]' >>"$CONFIG_HOME/rig.toml"

  run "$RIG" upgrade --dry-run
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tskipped\tpinned:v3.2.0' || false
  rig_test_report_contains "$output" $'skill:archify\tskills-cli\tplanned\tupgrade' || false

  : >"$SKILLS_LOG"
  write_lock_entries "$TEST_HOME/.agents/.skill-lock.json" aaaa caveman archify
  write_lock_entries "$BATS_TEST_TMPDIR/updated-lock.json" bbbb caveman archify
  RIG_TEST_SKILLS_UPDATED_LOCK=$BATS_TEST_TMPDIR/updated-lock.json run "$RIG" upgrade
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tskipped\tpinned:v3.2.0' || false
  rig_test_report_contains "$output" $'skill:archify\tskills-cli\tcompleted\tupgrade' || false
  grep -F 'update archify --global --yes' "$SKILLS_LOG"
  ! grep -F 'update caveman' "$SKILLS_LOG" || false
}

@test "a version suffix on the source pins the skill through install observation upgrade and export" {
  write_skill_config
  sed 's|^source = "JuliusBrussee/caveman"$|source = "JuliusBrussee/caveman@v3.2.0"|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/suffix.toml"
  mv "$CONFIG_HOME/suffix.toml" "$CONFIG_HOME/rig.toml"

  run "$RIG" show skill:caveman
  [ "$status" -eq 0 ]
  [[ "$output" == *$'Source: JuliusBrussee/caveman\nSource skill: caveman\nVersion: v3.2.0'* ]] || false

  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  grep -F 'add JuliusBrussee/caveman#v3.2.0 --global --skill caveman --agent claude-code --agent codex --yes --json' "$SKILLS_LOG"

  present_caveman
  write_skills_lock v3.2.0
  run "$RIG" status
  [ "$status" -eq 0 ]
  output_has_table_row $'caveman\tskills-cli\tpresent\tverified-pin:v3.2.0'

  write_skills_lock v3.1.0
  run "$RIG" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *'skill.caveman: drifted (version-mismatch:installed=v3.1.0); owner=skills-cli; action=reinstall-declared-version-with-rig-apply'* ]] || false

  : >"$SKILLS_LOG"
  run "$RIG" upgrade
  [ "$status" -eq 0 ]
  rig_test_report_contains "$output" $'skill:caveman\tskills-cli\tskipped\tpinned:v3.2.0' || false
  ! grep -F 'update caveman' "$SKILLS_LOG" || false

  sed 's|^source = "JuliusBrussee/caveman@v3.2.0"$|source = "JuliusBrussee/caveman#47c61be2d10a354f0c5cbe2b90959d24c06b16c6"|' \
    "$CONFIG_HOME/rig.toml" >"$CONFIG_HOME/fragment.toml"
  mv "$CONFIG_HOME/fragment.toml" "$CONFIG_HOME/rig.toml"
  rm "$TEST_HOME/.agents/.skill-lock.json"
  printf '%s\n' '[]' >"$SKILLS_JSON"
  : >"$SKILLS_LOG"
  run "$RIG" apply --scope skills
  [ "$status" -eq 0 ]
  grep -F 'add JuliusBrussee/caveman#47c61be2d10a354f0c5cbe2b90959d24c06b16c6 --global --skill caveman' "$SKILLS_LOG"

  export_dir=$BATS_TEST_TMPDIR/suffix-export
  run "$RIG" export --profile public --output "$export_dir"
  [ "$status" -eq 0 ]
  ! grep -E 'JuliusBrussee/caveman#|@v3|v3\.2|47c61be' "$export_dir/rig.json" || false
  grep -F '"source": "https://github.com/JuliusBrussee/caveman"' "$export_dir/rig.json"
}
