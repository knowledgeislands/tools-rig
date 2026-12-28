# rig-module: 40-publication-lifecycle
# shellcheck shell=bash
# Cross-module state is intentionally consumed by later assembled modules.
# shellcheck disable=SC2004,SC2034,SC2094

rig_publication_base_url() {
  local base_url authority host port remainder

  base_url=$1
  case "$base_url" in
    http://*|https://*) ;;
    *) rig_fail "publication base-url must be an absolute HTTP or HTTPS URL" || return ;;
  esac
  case "$base_url" in
    *\?*|*\#*)
      rig_fail "publication base-url must not contain a query or fragment" || return
      ;;
  esac
  case "$base_url" in
    *[[:space:]\<\>\"\']*)
      rig_fail "publication base-url contains an unsafe character" || return
      ;;
  esac
  authority=${base_url#*://}
  authority=${authority%%/*}
  [ -n "$authority" ] || rig_fail "publication base-url must name a host" || return
  case "$authority" in
    *@*) rig_fail "publication base-url must not contain user information" || return ;;
    \[*\]*)
      host=${authority#\[}
      remainder=${host#*\]}
      host=${host%%\]*}
      [ -n "$host" ] || rig_fail "publication base-url must name a host" || return
      case "$host" in
        *[!0-9A-Fa-f:.]*) rig_fail "publication base-url has invalid IPv6 host" || return ;;
      esac
      case "$remainder" in
        '') ;;
        :*)
          port=${remainder#:}
          case "$port" in
            ''|*[!0-9]*) rig_fail "publication base-url has invalid port" || return ;;
          esac
          ;;
        *) rig_fail "publication base-url has invalid authority" || return ;;
      esac
      ;;
    *:*)
      host=${authority%%:*}
      port=${authority#*:}
      case "$port" in
        ''|*[!0-9]*|*:* ) rig_fail "publication base-url has invalid port" || return ;;
      esac
      ;;
    *) host=$authority ;;
  esac
  case "$host" in
    ''|.*|*.|*..*|-*|*-|*[!A-Za-z0-9._~-]*)
      rig_fail "publication base-url has invalid host" || return
      ;;
  esac
  case "$base_url" in
    */) ;;
    *) base_url=$base_url/ ;;
  esac
  RIG_VALUE=$base_url
}

rig_render_json_values() {
  local section_name field selected_only index value printed

  section_name=$1
  field=$2
  selected_only=$3
  rig_collect_field_values "$section_name" "$field" || return
  printf '['
  index=0
  printed=0
  while [ "$index" -lt "${#RIG_QUERY_ITEMS[@]}" ]; do
    value=${RIG_QUERY_ITEMS[$index]}
    if [ "$selected_only" = no ] ||
      rig_array_contains "$value" "${RIG_SELECTED_TOOLS[@]}"; then
      [ "$printed" -eq 0 ] || printf ', '
      rig_json_escape "$value"
      printf '"%s"' "$RIG_VALUE"
      printed=$((printed + 1))
    fi
    index=$((index + 1))
  done
  printf ']'
}

rig_render_public_category() {
  local category name purpose

  category=$1
  rig_get_value "category.$category" name || return
  name=$RIG_VALUE
  rig_get_value "category.$category" purpose || return
  purpose=$RIG_VALUE
  rig_json_escape "$category"
  printf '        {"id": "%s", ' "$RIG_VALUE"
  rig_json_escape "$name"
  printf '"name": "%s", ' "$RIG_VALUE"
  rig_json_escape "$purpose"
  printf '"purpose": "%s"}' "$RIG_VALUE"
}

rig_render_public_tool() {
  local tool name category purpose rationale

  tool=$1
  rig_get_value "tool.$tool" name || return
  name=$RIG_VALUE
  rig_get_value "tool.$tool" category || return
  category=$RIG_VALUE
  rig_get_value "tool.$tool" purpose || return
  purpose=$RIG_VALUE
  rig_get_value "tool.$tool" rationale || return
  rationale=$RIG_VALUE

  rig_json_escape "$tool"
  printf '        {\n          "id": "%s",\n' "$RIG_VALUE"
  rig_json_escape "$name"
  printf '          "name": "%s",\n' "$RIG_VALUE"
  rig_json_escape "$category"
  printf '          "category": "%s",\n' "$RIG_VALUE"
  rig_json_escape "$purpose"
  printf '          "purpose": "%s",\n' "$RIG_VALUE"
  rig_json_escape "$rationale"
  printf '          "rationale": "%s",\n' "$RIG_VALUE"
  printf '          "platforms": '
  rig_render_json_values "tool.$tool" platform no || return
  printf ',\n          "relationships": {\n'
  printf '            "requires": '
  rig_render_json_values "tool.$tool" requires yes || return
  printf ',\n            "related": '
  rig_render_json_values "tool.$tool" related yes || return
  printf ',\n            "alternatives": '
  rig_render_json_values "tool.$tool" alternative yes || return
  printf '\n          }\n        }'
}

rig_render_public_skill() {
  local skill name purpose rationale public_source

  skill=$1
  rig_get_value "skill.$skill" name || return
  name=$RIG_VALUE
  rig_get_value "skill.$skill" purpose || return
  purpose=$RIG_VALUE
  rig_get_value "skill.$skill" rationale || return
  rationale=$RIG_VALUE
  public_source=
  if rig_get_value "skill.$skill" public-source; then public_source=$RIG_VALUE; fi
  rig_json_escape "$skill"; printf '        {"id": "%s", ' "$RIG_VALUE"
  rig_json_escape "$name"; printf '"name": "%s", ' "$RIG_VALUE"
  rig_json_escape "$purpose"; printf '"purpose": "%s", ' "$RIG_VALUE"
  rig_json_escape "$rationale"; printf '"rationale": "%s"' "$RIG_VALUE"
  if [ -n "$public_source" ]; then
    rig_json_escape "$public_source"; printf ', "source": "%s"' "$RIG_VALUE"
  fi
  printf '}'
}

rig_render_publication_json() {
  local title profile base_url tool category index
  local -a categories

  title=$1
  profile=$2
  base_url=$3

  categories=()
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_TOOLS[@]}" ]; do
    tool=${RIG_SELECTED_TOOLS[$index]}
    rig_get_value "tool.$tool" category || return
    category=$RIG_VALUE
    if [ "${#categories[@]}" -eq 0 ] ||
      ! rig_array_contains "$category" "${categories[@]}"; then
      categories[${#categories[@]}]=$category
    fi
    index=$((index + 1))
  done
  RIG_QUERY_ITEMS=("${categories[@]+"${categories[@]}"}")
  rig_sort_query_items
  categories=("${RIG_QUERY_ITEMS[@]+"${RIG_QUERY_ITEMS[@]}"}")

  printf '{\n  "format": "rig-publication",\n  "version": 1,\n  "publication": {\n'
  rig_json_escape "$profile"
  printf '    "id": "%s",\n' "$RIG_VALUE"
  rig_json_escape "$title"
  printf '    "title": "%s",\n' "$RIG_VALUE"
  if [ -n "$base_url" ]; then
    rig_json_escape "$base_url"
    printf '    "canonical_url": "%s"\n  },\n  "profile": {\n' "$RIG_VALUE"
  else
    printf '    "canonical_url": null\n  },\n  "profile": {\n'
  fi
  rig_json_escape "$profile"
  printf '    "id": "%s",\n    "categories": [\n' "$RIG_VALUE"
  index=0
  while [ "$index" -lt "${#categories[@]}" ]; do
    [ "$index" -eq 0 ] || printf ',\n'
    rig_render_public_category "${categories[$index]}" || return
    index=$((index + 1))
  done
  printf '\n    ],\n    "tools": [\n'
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_TOOLS[@]}" ]; do
    [ "$index" -eq 0 ] || printf ',\n'
    rig_render_public_tool "${RIG_SELECTED_TOOLS[$index]}" || return
    index=$((index + 1))
  done
  printf '\n    ],\n    "skills": [\n'
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_SKILLS[@]}" ]; do
    [ "$index" -eq 0 ] || printf ',\n'
    rig_render_public_skill "${RIG_SELECTED_SKILLS[$index]}" || return
    index=$((index + 1))
  done
  printf '\n    ]\n  }\n}\n'
}

rig_export_cleanup() {
  if [ -n "${RIG_EXPORT_TEMP:-}" ] && [ "$RIG_EXPORT_TEMP" != / ]; then
    rm -rf -- "$RIG_EXPORT_TEMP"
  fi
}

rig_export_interrupted() {
  local exit_code

  exit_code=$1
  trap - HUP INT TERM
  rig_progress_interrupted
  rig_export_cleanup
  exit "$exit_code"
}

rig_replace_export_tree() {
  local target report parent basename temporary backup suffix

  target=$1
  report=${2:-yes}
  while [ "$target" != / ] && [ "${target%/}" != "$target" ]; do
    target=${target%/}
  done
  case "$target" in
    ''|/|.|..)
      rig_fail "unsafe export output directory: $1" || return
      ;;
  esac
  basename=${target##*/}
  case "$basename" in
    ''|.|..)
      rig_fail "unsafe export output directory: $1" || return
      ;;
  esac
  if [ "$target" = "$basename" ]; then
    parent=.
  else
    parent=${target%/*}
    [ -n "$parent" ] || parent=/
  fi
  [ -d "$parent" ] || rig_fail "export output parent is not a directory: $parent" || return
  [ ! -L "$target" ] || rig_fail "export output must not be a symlink: $target" || return
  if [ -e "$target" ] && [ ! -d "$target" ]; then
    rig_fail "export output is not a directory: $target" || return
  fi

  suffix=$$
  temporary=$parent/.$basename.rig-export.$suffix
  while [ -e "$temporary" ] || [ -L "$temporary" ]; do
    suffix=$((suffix + 1))
    temporary=$parent/.$basename.rig-export.$suffix
  done
  mkdir -- "$temporary" || rig_fail "cannot create export staging directory: $temporary" || return
  RIG_EXPORT_TEMP=$temporary
  trap 'rig_progress_cleanup; rig_export_cleanup' EXIT
  trap 'rig_export_interrupted 129' HUP
  trap 'rig_export_interrupted 130' INT
  trap 'rig_export_interrupted 143' TERM
  rig_render_publication_json \
    "$RIG_EXPORT_TITLE" "$RIG_RESOLVED_PROFILE" "$RIG_PUBLICATION_BASE_URL" \
    >"$temporary/rig.json" || return

  [ ! -L "$target" ] || rig_fail "export output became a symlink: $target" || return
  if [ -e "$target" ]; then
    [ -d "$target" ] || rig_fail "export output is not a directory: $target" || return
    backup=$parent/.$basename.rig-previous.$suffix
    while [ -e "$backup" ] || [ -L "$backup" ]; do
      suffix=$((suffix + 1))
      backup=$parent/.$basename.rig-previous.$suffix
    done
    mv -- "$target" "$backup" || rig_fail "cannot replace export output: $target" || return
    if ! mv -- "$temporary" "$target"; then
      mv -- "$backup" "$target" || true
      rig_fail "cannot install export output: $target" || return
    fi
    RIG_EXPORT_TEMP=
    rm -rf -- "$backup" || rig_fail "cannot remove replaced export tree: $backup" || return
  else
    mv -- "$temporary" "$target" || rig_fail "cannot install export output: $target" || return
    RIG_EXPORT_TEMP=
  fi
  trap rig_progress_cleanup EXIT
  trap 'rig_progress_signal 129' HUP
  trap 'rig_progress_signal 130' INT
  trap 'rig_progress_signal 143' TERM
  if [ "$report" = yes ]; then
    printf 'Exported profile %s to %s\n' "$RIG_RESOLVED_PROFILE" "$target"
  fi
}

rig_command_export() {
  local output profile platform title base_url native_status

  profile=
  output=
  title=
  base_url=
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help)
        rig_command_help export
        return
        ;;
      --profile|--output|--title|--base-url)
        [ "$#" -ge 2 ] && [ -n "$2" ] ||
          syntax_error "$1 requires a value" || return
        case "$1" in
          --profile) profile=$2 ;;
          --output) output=$2 ;;
          --title) title=$2 ;;
          --base-url) base_url=$2 ;;
        esac
        shift 2
        ;;
      *) syntax_error "unexpected $1" || return ;;
    esac
  done
  [ -n "$profile" ] && [ -n "$output" ] ||
    rig_command_syntax_error export ||
    return
  rig_load_config || return
  rig_valid_id "$profile" && rig_reference_exists profile "$profile" ||
    rig_fail "unknown profile '$profile'" || return
  rig_profile_kind "$profile" || return
  [ "$RIG_VALUE" = view ] ||
    rig_fail "profile '$profile' must be a non-appliable view to export" || return
  if [ -n "$base_url" ]; then
    rig_publication_base_url "$base_url" || return
    RIG_PUBLICATION_BASE_URL=$RIG_VALUE
  else
    RIG_PUBLICATION_BASE_URL=
  fi
  if [ -z "$title" ]; then
    if rig_get_value "profile.$profile" name; then
      title=$RIG_VALUE
    else
      title=$profile
    fi
  fi
  rig_current_platform || return
  platform=$RIG_VALUE
  rig_resolve_publication_profile "$profile" "$platform" || return
  RIG_EXPORT_TITLE=$title
  (
    umask 022
    trap rig_progress_cleanup EXIT
    trap 'rig_progress_signal 129' HUP
    trap 'rig_progress_signal 130' INT
    trap 'rig_progress_signal 143' TERM
    trap rig_progress_resize WINCH
    rig_progress_start 'public data export' 1
    rig_progress_begin "$profile" declaration
    if rig_replace_export_tree "$output"; then
      rig_progress_result succeeded "$profile" declaration
      rig_progress_finish
    else
      native_status=$?
      rig_progress_result failed "$profile" declaration
      rig_progress_finish
      return "$native_status"
    fi
  )
}

rig_lifecycle_supported() {
  case "$1:$2" in
    upgrade:homebrew|upgrade:mas|upgrade:uv|upgrade:mise|upgrade:npm|upgrade:skills-cli) return 0 ;;
  esac
  return 1
}

rig_lifecycle_add_task() {
  local key label provider binding supported tool index

  key=$1
  label=$2
  provider=$3
  binding=$4
  supported=$5
  tool=$6
  index=0
  while [ "$index" -lt "${#RIG_LIFECYCLE_KEYS[@]}" ]; do
    [ "${RIG_LIFECYCLE_KEYS[$index]}" != "$key" ] || return 0
    index=$((index + 1))
  done
  RIG_LIFECYCLE_KEYS[${#RIG_LIFECYCLE_KEYS[@]}]=$key
  RIG_LIFECYCLE_LABELS[${#RIG_LIFECYCLE_LABELS[@]}]=$label
  RIG_LIFECYCLE_PROVIDERS[${#RIG_LIFECYCLE_PROVIDERS[@]}]=$provider
  RIG_LIFECYCLE_BINDINGS[${#RIG_LIFECYCLE_BINDINGS[@]}]=$binding
  RIG_LIFECYCLE_SUPPORTED[${#RIG_LIFECYCLE_SUPPORTED[@]}]=$supported
  RIG_LIFECYCLE_TOOLS[${#RIG_LIFECYCLE_TOOLS[@]}]=$tool
}

rig_collect_lifecycle_tasks() {
  local action index tool binding provider adapter key label supported skill authority

  action=$1
  RIG_LIFECYCLE_KEYS=()
  RIG_LIFECYCLE_LABELS=()
  RIG_LIFECYCLE_PROVIDERS=()
  RIG_LIFECYCLE_BINDINGS=()
  RIG_LIFECYCLE_SUPPORTED=()
  RIG_LIFECYCLE_EXECUTABLES=()
  RIG_LIFECYCLE_TOOLS=()
  RIG_LIFECYCLE_DETAILS=()
  index=0
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    tool=${RIG_PLAN_TOOLS[$index]}
    binding=${RIG_PLAN_BINDINGS[$index]}
    provider=${RIG_PLAN_PROVIDERS[$index]}
    if [ -n "$binding" ]; then
      rig_provider_adapter "$provider" || return 2
      adapter=$RIG_VALUE
      supported=0
      rig_lifecycle_supported "$action" "$adapter" && supported=1
      key=$provider:$binding
      label=$tool
      rig_lifecycle_add_task "$key" "$label" "$provider" "$binding" "$supported" "$tool"
    fi
    index=$((index + 1))
  done
  if [ "$action" = upgrade ]; then
    for skill in "${RIG_SELECTED_SKILLS[@]+"${RIG_SELECTED_SKILLS[@]}"}"; do
      rig_get_value "skill.$skill" authority || return 2
      authority=$RIG_VALUE
      supported=0
      [ "$authority" != skills-cli ] || supported=1
      rig_lifecycle_add_task "skill:$skill" "skill:$skill" "$authority" "skill.$skill" \
        "$supported" "$skill"
    done
  fi
}

rig_lifecycle_executable() {
  local provider binding adapter kind

  provider=$1
  binding=$2
  rig_provider_adapter "$provider" || return 2
  adapter=$RIG_VALUE
  kind=tool
  if [ -n "$binding" ] && rig_get_value "$binding" kind; then
    kind=$RIG_VALUE
  fi
  rig_provider_executable "$provider" "$adapter" "$kind"
}

rig_lifecycle_unavailable() {
  local detail message

  detail=$1
  message=$2
  RIG_LIFECYCLE_PREFLIGHT_DETAIL=$detail
  [ "${RIG_LIFECYCLE_PREFLIGHT_SOFT:-0}" -eq 0 ] || return 1
  rig_fail "$message"
}

rig_preflight_lifecycle_task() {
  local action provider binding adapter executable tool

  action=$1
  provider=$2
  binding=$3
  case "$binding" in
    skill.*)
      rig_preflight_skill "${binding#skill.}" ||
        rig_lifecycle_unavailable "${RIG_SKILL_PREFLIGHT_DETAIL:-preflight-failed}" \
          "skill '${binding#skill.}' upgrade unavailable: ${RIG_SKILL_PREFLIGHT_DETAIL:-preflight-failed}" || return
      rig_provider_executable skills-cli skills-cli skill || return 2
      return 0
      ;;
  esac
  rig_provider_adapter "$provider" || return 2
  adapter=$RIG_VALUE
  rig_lifecycle_supported "$action" "$adapter" || return 0
  rig_lifecycle_executable "$provider" "$binding" || return 2
  executable=$RIG_VALUE
  rig_executable_available "$executable" ||
    rig_lifecycle_unavailable executable-unavailable \
      "provider '$provider' lifecycle executable unavailable: $executable" || return
  if [ -n "$binding" ]; then
    rig_section_index "$binding" || return 2
    tool=${RIG_SECTION_IDS[$RIG_INDEX]}
    rig_preflight_tool_clis "$tool" "$binding" "$provider" ||
      rig_lifecycle_unavailable cli-preflight-failed "tool '$tool' CLI preflight failed" || return
  fi
  RIG_VALUE=$executable
  RIG_VALUE=$executable
}

rig_execute_lifecycle_task() {
  local action provider binding executable adapter kind locator normalized native_status tool

  action=$1
  provider=$2
  binding=$3
  executable=$4
  case "$binding" in
    skill.*)
      rig_skill_source_name "${binding#skill.}" || return 2
      "$executable" update "$RIG_VALUE" --global --yes 1>&2
      return
      ;;
  esac
  rig_provider_adapter "$provider" || return 2
  adapter=$RIG_VALUE
  # Homebrew's own documented way to say that nobody is watching.
  if [ "$RIG_UNATTENDED" -eq 1 ] && [ "$adapter" = homebrew ]; then
    export NONINTERACTIVE=1
  fi
  kind=
  locator=
  if [ -n "$binding" ]; then
    rig_get_value "$binding" kind || return 2
    kind=$RIG_VALUE
    rig_get_value "$binding" locator || return 2
    locator=$RIG_VALUE
  fi

  case "$action:$adapter" in
    upgrade:homebrew)
      "$executable" upgrade "--$kind" "$locator" 1>&2
      ;;
    upgrade:mas)
      "$executable" upgrade "$locator" 1>&2
      ;;
    upgrade:uv)
      rig_normalize_provider_identity "$adapter" "$kind" "$locator"
      normalized=$RIG_VALUE
      if rig_uv_tool_broken "$executable" "$normalized"; then
        RIG_INVOKE_ARGUMENTS=()
        rig_append_uv_install_arguments "$binding" || return 2
        "$executable" tool install --reinstall "${RIG_INVOKE_ARGUMENTS[@]+"${RIG_INVOKE_ARGUMENTS[@]}"}" "$locator" 1>&2
      else
        "$executable" tool upgrade "$normalized" 1>&2
      fi
      ;;
    upgrade:mise)
      "$executable" upgrade "$locator" 1>&2
      ;;
    upgrade:npm)
      "$executable" install --global "$locator" 1>&2
      ;;
    *) return 2 ;;
  esac
  native_status=$?
  [ "$native_status" -eq 0 ] || return "$native_status"
  if [ -n "$binding" ]; then
    rig_section_index "$binding" || return 2
    tool=${RIG_SECTION_IDS[$RIG_INDEX]}
    rig_apply_tool_clis "$tool" "$binding" "$provider"
  fi
}

# A native upgrade that exits 0 has not necessarily changed anything: a Skills
# CLI that finds no such skill, or a manager whose tool is already current, also
# exits 0. Rig therefore reads a bounded, structured fingerprint of the one task
# before and after the native command and reports the effect, not the status.
# Sets RIG_UPGRADE_FINGERPRINT_STATE to present (with RIG_UPGRADE_FINGERPRINT as
# the evidence), absent (the provider does not have it installed) or unknown
# (no structured signal, or the read failed), and never fails. Homebrew and the
# App Store decide currency before dispatch from their outdated lists, so they
# report unknown here and keep that earlier verdict.
rig_upgrade_fingerprint() {
  local provider binding adapter kind locator identity name evidence index wanted line
  local -a names

  provider=$1
  binding=$2
  RIG_UPGRADE_FINGERPRINT_STATE=unknown
  RIG_UPGRADE_FINGERPRINT=
  case "$binding" in
    skill.*)
      # The Skills CLI's global lock records each installed skill's folder hash
      # and commit, and the CLI rewrites an entry only when it changes the skill.
      rig_skill_source_name "${binding#skill.}" || return 0
      rig_owner_fold_case "$RIG_VALUE"
      wanted=$RIG_VALUE
      RIG_SKILLS_LOCK_LOADED=0
      rig_skills_cli_load_lock
      case "$RIG_SKILLS_LOCK_STATUS" in
        ok) ;;
        lock-missing) RIG_UPGRADE_FINGERPRINT_STATE=absent; return 0 ;;
        *) return 0 ;;
      esac
      RIG_UPGRADE_FINGERPRINT_STATE=absent
      index=0
      while [ "$index" -lt "${#RIG_SKILLS_LOCK_NAMES[@]}" ]; do
        rig_owner_fold_case "${RIG_SKILLS_LOCK_NAMES[$index]}"
        if [ "$RIG_VALUE" = "$wanted" ]; then
          RIG_UPGRADE_FINGERPRINT_STATE=present
          RIG_UPGRADE_FINGERPRINT=${RIG_SKILLS_LOCK_ENTRIES[$index]-}
          return 0
        fi
        index=$((index + 1))
      done
      return 0
      ;;
    '') return 0 ;;
  esac
  rig_provider_adapter "$provider" || return 0
  adapter=$RIG_VALUE
  rig_get_value "$binding" kind || return 0
  kind=$RIG_VALUE
  rig_get_value "$binding" locator || return 0
  locator=$RIG_VALUE
  case "$adapter:$kind" in
    mise:tool)
      # mise which resolves the active installation path, which names its version.
      rig_mise_observation_executables "$binding" "$locator" || return 0
      names=("${RIG_OBSERVE_EXECUTABLES[@]}")
      evidence=
      for name in "${names[@]}"; do
        rig_prepare_builtin_invocation observe "$binding" "$provider" "$name" || return 0
        rig_capture_invocation "$RIG_EXECUTABLE" </dev/null 2>/dev/null
        case "$RIG_NATIVE_STATUS" in
          0) evidence="${evidence}${RIG_CAPTURED_OUTPUT}"$'\n' ;;
          1) RIG_UPGRADE_FINGERPRINT_STATE=absent; return 0 ;;
          *) return 0 ;;
        esac
      done
      RIG_UPGRADE_FINGERPRINT_STATE=present
      RIG_UPGRADE_FINGERPRINT=$evidence
      ;;
    uv:tool)
      # uv tool list names each tool with its installed version.
      rig_prepare_builtin_invocation observe "$binding" "$provider" || return 0
      rig_capture_invocation "$RIG_EXECUTABLE" </dev/null 2>/dev/null
      [ "$RIG_NATIVE_STATUS" -eq 0 ] || return 0
      rig_normalize_provider_identity "$adapter" "$kind" "$locator"
      identity=$RIG_VALUE
      RIG_UPGRADE_FINGERPRINT_STATE=absent
      while IFS= read -r line; do
        [ "${line%% *}" = "$identity" ] || continue
        RIG_UPGRADE_FINGERPRINT_STATE=present
        RIG_UPGRADE_FINGERPRINT=$line
        return 0
      done <<< "$RIG_CAPTURED_OUTPUT"
      ;;
    npm:global)
      # npm list names the installed package with its version, and exits 1 without it.
      rig_prepare_builtin_invocation observe "$binding" "$provider" || return 0
      rig_capture_invocation "$RIG_EXECUTABLE" </dev/null 2>/dev/null
      case "$RIG_NATIVE_STATUS" in
        0)
          RIG_UPGRADE_FINGERPRINT_STATE=present
          RIG_UPGRADE_FINGERPRINT=$RIG_CAPTURED_OUTPUT
          ;;
        1) RIG_UPGRADE_FINGERPRINT_STATE=absent ;;
      esac
      ;;
  esac
  return 0
}

# Homebrew's own outdated lists, read once per upgrade so Rig plans and runs only
# what is really outdated. Casks include the self-updating ones Homebrew would
# otherwise hide. rig_homebrew_outdated sets RIG_OUTDATED_FORMULAE and
# RIG_OUTDATED_CASKS (names) and RIG_OUTDATED_FORMULA_ROWS and RIG_OUTDATED_CASK_ROWS
# (name, installed and current version, tab separated, one per line).
rig_homebrew_parse_outdated() {
  local text line name from to rows names
  local pattern='^([^[:space:]]+) \((.*)\) (<|!=) (.*)$'

  text=$1
  rows=
  names=
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    from=
    to=
    if [[ $line =~ $pattern ]]; then
      name=${BASH_REMATCH[1]}
      from=${BASH_REMATCH[2]}
      to=${BASH_REMATCH[4]}
    else
      name=${line%%[[:space:]]*}
    fi
    names="${names}${name}"$'\n'
    rows="${rows}${name}"$'\t'"${from}"$'\t'"${to}"$'\n'
  done <<< "$text"
  RIG_PARSED_NAMES=${names%$'\n'}
  RIG_PARSED_ROWS=${rows%$'\n'}
}

rig_homebrew_outdated() {
  local executable text

  executable=$1
  RIG_OUTDATED_FORMULAE=
  RIG_OUTDATED_CASKS=
  RIG_OUTDATED_FORMULA_ROWS=
  RIG_OUTDATED_CASK_ROWS=
  text=$("$executable" outdated --formula --verbose </dev/null 2>/dev/null) || return 1
  rig_homebrew_parse_outdated "$text"
  RIG_OUTDATED_FORMULAE=$RIG_PARSED_NAMES
  RIG_OUTDATED_FORMULA_ROWS=$RIG_PARSED_ROWS
  text=$("$executable" outdated --cask --greedy-auto-updates --verbose </dev/null 2>/dev/null) || return 1
  rig_homebrew_parse_outdated "$text"
  RIG_OUTDATED_CASKS=$RIG_PARSED_NAMES
  RIG_OUTDATED_CASK_ROWS=$RIG_PARSED_ROWS
}

# Sets RIG_VER_FROM and RIG_VER_TO for one outdated formula or cask (empty when unknown).
rig_homebrew_versions() {
  local kind name rows row_name from to

  kind=$1
  name=${2##*/}
  RIG_VER_FROM=
  RIG_VER_TO=
  if [ "$kind" = cask ]; then rows=$RIG_OUTDATED_CASK_ROWS; else rows=$RIG_OUTDATED_FORMULA_ROWS; fi
  while IFS=$'\t' read -r row_name from to; do
    [ -n "$row_name" ] || continue
    if [ "${row_name##*/}" = "$name" ]; then
      RIG_VER_FROM=$from
      RIG_VER_TO=$to
      return 0
    fi
  done <<< "$rows"
  return 0
}

rig_homebrew_listed() {
  local list wanted line

  list=$1
  wanted=${2##*/}
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    [ "${line##*/}" != "$wanted" ] || return 0
  done <<< "$list"
  return 1
}

# A cask is never upgraded under a person's open app, and never when its own
# installer would ask for a password: both wait for the person.
# Prints the reason, or nothing when the upgrade may run.
rig_cask_waiting_reason() {
  local executable token info app pattern

  executable=$1
  token=$2
  info=$("$executable" info --cask --json=v2 "$token" </dev/null 2>/dev/null) || {
    printf 'cask-info-unavailable'
    return 0
  }
  case "$info" in
    *'"pkg"'*|*'"installer"'*) printf 'installer-needs-person'; return 0 ;;
  esac
  while IFS= read -r app; do
    [ -n "$app" ] || continue
    app=${app//\"/}
    pattern="/$app/Contents/"
    if pgrep -f -- "$pattern" >/dev/null 2>&1; then
      printf 'app-open:%s' "$app"
      return 0
    fi
  done < <(printf '%s' "$info" | grep -oE '"[^"/]+\.app"')
}

# Verdict for one Homebrew upgrade task: current, waiting:REASON, or empty to run.
rig_homebrew_verdict() {
  local executable kind locator reason

  executable=$1
  kind=$2
  locator=$3
  if [ "$kind" = cask ]; then
    rig_homebrew_listed "$RIG_OUTDATED_CASKS" "$locator" || { printf 'current'; return 0; }
    reason=$(rig_cask_waiting_reason "$executable" "$locator")
    [ -z "$reason" ] || printf 'waiting:%s' "$reason"
  else
    rig_homebrew_listed "$RIG_OUTDATED_FORMULAE" "$locator" || printf 'current'
  fi
}

rig_lifecycle_homebrew_row_verdict() {
  local action provider binding executable ready kind locator verdict

  action=$1
  provider=$2
  binding=$3
  executable=$4
  ready=$5
  [ "$action" = upgrade ] || return 0
  case "$binding" in ''|skill.*) return 0 ;; esac
  rig_provider_adapter "$provider" || return 0
  [ "$RIG_VALUE" = homebrew ] || return 0
  if [ "$ready" -ne 1 ]; then
    printf 'unavailable:outdated-check-failed'
    return 0
  fi
  rig_get_value "$binding" kind || return 0
  kind=$RIG_VALUE
  rig_get_value "$binding" locator || return 0
  locator=$RIG_VALUE
  rig_homebrew_verdict "$executable" "$kind" "$locator"
}

rig_lifecycle_requires_person() {
  local provider binding

  provider=$1
  binding=$2
  case "$binding" in
    ''|skill.*) return 1 ;;
  esac
  rig_provider_adapter "$provider" || return 1
  # A Mac App Store upgrade needs a person signed in to the App Store, which a
  # run with nobody watching cannot supply.
  [ "$RIG_VALUE" = mas ]
}

# Reads `mas outdated` once per run into RIG_MAS_OUTDATED_ROWS (id, from, to
# per line) and RIG_MAS_OUTDATED_STATE (ok or failed). Later calls reuse it.
rig_mas_outdated() {
  local executable text line id from to

  executable=$1
  [ -z "${RIG_MAS_OUTDATED_STATE-}" ] || return 0
  RIG_MAS_OUTDATED_ROWS=
  if ! text=$("$executable" outdated </dev/null 2>/dev/null); then
    RIG_MAS_OUTDATED_STATE=failed
    return 0
  fi
  RIG_MAS_OUTDATED_STATE=ok
  while IFS= read -r line; do
    [[ "$line" =~ ^[[:space:]]*([0-9]+)[[:space:]] ]] || continue
    id=${BASH_REMATCH[1]}
    from=
    to=
    if [[ "$line" =~ \(([^\(]*)[[:space:]]-\>[[:space:]]([^\)]*)\)[[:space:]]*$ ]]; then
      from=${BASH_REMATCH[1]}
      to=${BASH_REMATCH[2]}
    fi
    RIG_MAS_OUTDATED_ROWS="${RIG_MAS_OUTDATED_ROWS}${id}"$'\t'"${from}"$'\t'"${to}"$'\n'
  done <<< "$text"
}

# Sets RIG_VER_FROM and RIG_VER_TO for one outdated App Store application.
rig_mas_versions() {
  local wanted row_id from to

  wanted=$1
  RIG_VER_FROM=
  RIG_VER_TO=
  while IFS=$'\t' read -r row_id from to; do
    [ -n "$row_id" ] || continue
    if [ "$row_id" = "$wanted" ]; then
      RIG_VER_FROM=$from
      RIG_VER_TO=$to
      return 0
    fi
  done <<< "${RIG_MAS_OUTDATED_ROWS-}"
  return 0
}

# Sets RIG_MAS_VERDICT for one App Store row: outdated, current, or unavailable.
rig_mas_verdict() {
  local executable locator row_id from to

  executable=$1
  locator=$2
  RIG_MAS_VERDICT=unavailable
  rig_mas_outdated "$executable"
  [ "$RIG_MAS_OUTDATED_STATE" = ok ] || return 0
  while IFS=$'\t' read -r row_id from to; do
    [ -n "$row_id" ] || continue
    if [ "$row_id" = "$locator" ]; then
      RIG_MAS_VERDICT=outdated
      return 0
    fi
  done <<< "$RIG_MAS_OUTDATED_ROWS"
  RIG_MAS_VERDICT=current
}

rig_write_last_run_report() {
  local action status result detail summary rows state_home target staging observed

  action=$1
  status=$2
  result=$3
  detail=$4
  summary=$5
  rows=$6
  rig_effective_state_home || return 0
  state_home=$RIG_VALUE
  target=$state_home/last-upgrade
  mkdir -p "$state_home" 2>/dev/null || return 0
  [ -d "$state_home" ] || return 0
  if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
    printf 'rig: warning: last-run report target is not a regular file\n' >&2
    return 0
  fi
  observed=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null) || observed=
  staging=$state_home/.last-upgrade.$$
  {
    printf 'rig-last-run\t1\n'
    printf 'action\t%s\n' "$action"
    printf 'profile\t%s\n' "$RIG_RESOLVED_PROFILE"
    printf 'platform\t%s\n' "$RIG_RESOLVED_PLATFORM"
    printf 'finished\t%s\n' "$observed"
    printf 'status\t%s\n' "$status"
    printf 'result\t%s\n' "$result"
    printf 'detail\t%s\n' "$detail"
    printf 'summary\t%s\n' "$summary"
    printf 'TARGET\tPROVIDER\tRESULT\tDETAIL\n'
    [ -z "$rows" ] || printf '%s\n' "$rows"
  } >"$staging" 2>/dev/null || { rm -f "$staging"; return 0; }
  mv -f "$staging" "$target" 2>/dev/null || rm -f "$staging"
  return 0
}

# One record per upgrade row that completed or could not, kept as
# unit-separated fields: item, provider, type, result, reason, from, to.
rig_record_upgrade_row() {
  local row label provider result detail type from to rest sep

  row=$1
  type=$2
  from=$3
  to=$4
  sep=$'\037'
  label=${row%%$'\t'*}
  rest=${row#*$'\t'}
  provider=${rest%%$'\t'*}
  rest=${rest#*$'\t'}
  result=${rest%%$'\t'*}
  detail=${rest#*$'\t'}
  case "$result" in
    completed|waiting|failed|unavailable) ;;
    *) return 0 ;;
  esac
  RIG_UPGRADE_RECORDS="${RIG_UPGRADE_RECORDS}${label}${sep}${provider}${sep}${type}${sep}${result}${sep}${detail}${sep}${from}${sep}${to}"$'\n'
}

# Type of a declared row for the result file: formula and cask for Homebrew,
# skill for a skill, otherwise the provider's adapter name.
rig_lifecycle_row_type() {
  local provider binding adapter

  provider=$1
  binding=$2
  case "$binding" in skill.*) RIG_ROW_TYPE=skill; return 0 ;; esac
  rig_provider_adapter "$provider" || { RIG_ROW_TYPE=$provider; return 0; }
  adapter=$RIG_VALUE
  RIG_ROW_TYPE=$adapter
  if [ "$adapter" = homebrew ] && rig_get_value "$binding" kind; then
    RIG_ROW_TYPE=$RIG_VALUE
  fi
  return 0
}

# A self-updating cask Homebrew lists as outdated is upgraded like any other
# cask when nothing blocks it.
rig_lifecycle_greedy_outdated() {
  local action provider binding ready kind locator

  action=$1
  provider=$2
  binding=$3
  ready=$4
  [ "$action" = upgrade ] && [ "$ready" -eq 1 ] || return 1
  case "$binding" in ''|skill.*) return 1 ;; esac
  rig_provider_adapter "$provider" || return 1
  [ "$RIG_VALUE" = homebrew ] || return 1
  rig_get_value "$binding" kind || return 1
  kind=$RIG_VALUE
  [ "$kind" = cask ] || return 1
  rig_get_value "$binding" locator || return 1
  locator=$RIG_VALUE
  rig_homebrew_listed "$RIG_OUTDATED_CASKS" "$locator"
}

# Declared Homebrew items as "kind:name" lines, so Rig can tell which outdated
# formulae and casks nobody declared.
rig_lifecycle_declared_homebrew() {
  local index provider binding kind locator out

  out=
  index=0
  while [ "$index" -lt "${#RIG_LIFECYCLE_KEYS[@]}" ]; do
    provider=${RIG_LIFECYCLE_PROVIDERS[$index]}
    binding=${RIG_LIFECYCLE_BINDINGS[$index]}
    case "$binding" in
      ''|skill.*) ;;
      *)
        if rig_provider_adapter "$provider" && [ "$RIG_VALUE" = homebrew ] &&
          rig_get_value "$binding" kind; then
          kind=$RIG_VALUE
          if rig_get_value "$binding" locator; then
            locator=$RIG_VALUE
            out="${out}${kind}:${locator##*/}"$'\n'
          fi
        fi
        ;;
    esac
    index=$((index + 1))
  done
  RIG_DECLARED_HOMEBREW=$out
}

# Classify a row that waits for a person: sets RIG_WAIT_KIND, RIG_WAIT_LABEL,
# RIG_WAIT_ACTION and RIG_WAIT_COMMAND (the last may be empty).
rig_upgrade_wait_info() {
  local item type reason name

  item=$1
  type=$2
  reason=$3
  RIG_WAIT_COMMAND=
  case "$reason" in
    app-open:*)
      name=${reason#app-open:}
      name=${name%.app}
      RIG_WAIT_KIND=open-app
      RIG_WAIT_LABEL="$name is open"
      RIG_WAIT_ACTION="Quit $name when convenient; the next nightly run upgrades it, or run rig upgrade."
      RIG_WAIT_COMMAND="rig upgrade"
      ;;
    installer-needs-person)
      RIG_WAIT_KIND=installer-password
      RIG_WAIT_LABEL="$item needs its installer"
      RIG_WAIT_ACTION="Run the command in a terminal and enter your password when asked."
      RIG_WAIT_COMMAND="brew upgrade --cask $item"
      ;;
    interactive-required)
      RIG_WAIT_KIND=interactive-app-store
      RIG_WAIT_LABEL="$item needs the App Store"
      RIG_WAIT_ACTION="Update it in the App Store, or run mas upgrade in a terminal."
      RIG_WAIT_COMMAND="mas upgrade"
      ;;
    not-installed)
      RIG_WAIT_KIND=failure
      RIG_WAIT_LABEL="$item is not installed"
      RIG_WAIT_ACTION="Run rig apply to install it; the next run then keeps it upgraded."
      RIG_WAIT_COMMAND="rig apply"
      ;;
    *)
      RIG_WAIT_KIND=failure
      RIG_WAIT_LABEL="$item did not upgrade"
      RIG_WAIT_ACTION="Run rig upgrade in a terminal, read the error, and tell Kitteth if it persists."
      RIG_WAIT_COMMAND="rig upgrade"
      ;;
  esac
}

rig_json_nullable() {
  if [ -z "$1" ]; then
    printf null
  else
    rig_json_escape "$1"
    printf '"%s"' "$RIG_VALUE"
  fi
}

# The stable machine-readable result of the last real upgrade run, one file per
# machine: ${state}/last-upgrade.json, rewritten after every run that is not a dry run.
rig_build_upgrade_json() {
  local sep item provider type rrow reason from to

  sep=$'\037'
  RIG_UPGRADE_COMPLETED_JSON=
  RIG_UPGRADE_WAITING_JSON=
  while IFS=$sep read -r item provider type rrow reason from to; do
    [ -n "$item" ] || continue
    if [ "$rrow" = completed ]; then
      RIG_UPGRADE_COMPLETED_JSON="${RIG_UPGRADE_COMPLETED_JSON}${RIG_UPGRADE_COMPLETED_JSON:+,}"$'\n    {"item": '
      RIG_UPGRADE_COMPLETED_JSON="${RIG_UPGRADE_COMPLETED_JSON}$(rig_json_nullable "$item"), \"provider\": $(rig_json_nullable "$provider"), \"type\": $(rig_json_nullable "$type"), \"from\": $(rig_json_nullable "$from"), \"to\": $(rig_json_nullable "$to")}"
    else
      rig_upgrade_wait_info "$item" "$type" "$reason"
      RIG_UPGRADE_WAITING_JSON="${RIG_UPGRADE_WAITING_JSON}${RIG_UPGRADE_WAITING_JSON:+,}"$'\n    {"item": '
      RIG_UPGRADE_WAITING_JSON="${RIG_UPGRADE_WAITING_JSON}$(rig_json_nullable "$item"), \"provider\": $(rig_json_nullable "$provider"), \"type\": $(rig_json_nullable "$type"), \"kind\": $(rig_json_nullable "$RIG_WAIT_KIND"), \"label\": $(rig_json_nullable "$RIG_WAIT_LABEL"), \"reason\": $(rig_json_nullable "$reason"), \"from\": $(rig_json_nullable "$from"), \"to\": $(rig_json_nullable "$to"), \"action\": $(rig_json_nullable "$RIG_WAIT_ACTION"), \"command\": $(rig_json_nullable "$RIG_WAIT_COMMAND")}"
    fi
  done <<< "$RIG_UPGRADE_RECORDS"
}

rig_write_last_upgrade_json() {
  local status result counts state_home target staging observed host
  local completed_json waiting_json

  status=$1
  result=$2
  counts=$3
  rig_effective_state_home || return 0
  state_home=$RIG_VALUE
  target=$state_home/last-upgrade.json
  mkdir -p "$state_home" 2>/dev/null || return 0
  [ -d "$state_home" ] || return 0
  if [ -L "$target" ] || { [ -e "$target" ] && [ ! -f "$target" ]; }; then
    printf 'rig: warning: last-upgrade.json target is not a regular file\n' >&2
    return 0
  fi
  observed=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null) || observed=
  host=$(uname -n 2>/dev/null) || host=
  host=${host%%.*}
  rig_build_upgrade_json
  completed_json=$RIG_UPGRADE_COMPLETED_JSON
  waiting_json=$RIG_UPGRADE_WAITING_JSON
  staging=$state_home/.last-upgrade.json.$$
  {
    printf '{\n  "schema": 1,\n  "rig": %s,\n' "$(rig_json_nullable "$RIG_VERSION")"
    printf '  "finished_at": %s,\n  "host": %s,\n' "$(rig_json_nullable "$observed")" "$(rig_json_nullable "$host")"
    printf '  "profile": %s,\n  "platform": %s,\n' "$(rig_json_nullable "$RIG_RESOLVED_PROFILE")" "$(rig_json_nullable "$RIG_RESOLVED_PLATFORM")"
    printf '  "unattended": %s,\n' "$([ "$RIG_UNATTENDED" -eq 1 ] && printf true || printf false)"
    printf '  "result": %s,\n  "status": %s,\n' "$(rig_json_nullable "$result")" "$status"
    printf '  "counts": {%s},\n' "$counts"
    printf '  "waiting": [%s%s],\n' "$waiting_json" "${waiting_json:+$'\n  '}"
    printf '  "completed": [%s%s]\n}\n' "$completed_json" "${completed_json:+$'\n  '}"
  } >"$staging" 2>/dev/null || { rm -f "$staging"; return 0; }
  mv -f "$staging" "$target" 2>/dev/null || rm -f "$staging"
  return 0
}

# After an upgrade, restart each selected running launchd service whose subject
# tool is newer than its process (RIG-ORCH-048). A dry run lists the services
# that are stale now or whose tool has a planned upgrade. Prints one row each
# and counts them in RIG_RESTART_COMPLETED, RIG_RESTART_FAILED and
# RIG_RESTART_PLANNED; RIG_RESTART_ROWS carries the rows for the unattended report.
rig_lifecycle_restart_services() {
  local dry_run touched index section_name tool label row

  dry_run=$1
  touched=$2
  RIG_RESTART_COMPLETED=0
  RIG_RESTART_FAILED=0
  RIG_RESTART_PLANNED=0
  RIG_RESTART_ROWS=
  index=0
  while [ "$index" -lt "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" ]; do
    section_name=${RIG_RESOURCE_PLAN_SECTIONS[$index]}
    index=$((index + 1))
    tool=
    if rig_service_stale "$section_name"; then
      tool=$RIG_SERVICE_STALE_TOOL
    elif [ "$dry_run" -eq 1 ] && rig_service_restartable "$section_name"; then
      case $'\n'"$touched" in *$'\n'"$RIG_SERVICE_TOOL"$'\n'*) tool=$RIG_SERVICE_TOOL ;; esac
    fi
    [ -n "$tool" ] || continue
    if [ "$dry_run" -eq 1 ]; then
      row=$(printf '%s\tlaunchd\tplanned\trestart-after:%s' "$section_name" "$tool")
      RIG_RESTART_PLANNED=$((RIG_RESTART_PLANNED + 1))
    else
      rig_get_value "$section_name" locator || return 2
      label=$RIG_VALUE
      RIG_OBSERVATION_DETAIL=
      if rig_launchd_restart "$label"; then
        row=$(printf '%s\tlaunchd\tcompleted\trestart-after:%s' "$section_name" "$tool")
        RIG_RESTART_COMPLETED=$((RIG_RESTART_COMPLETED + 1))
      else
        row=$(printf '%s\tlaunchd\tfailed\trestart-failed:%s' "$section_name" "${RIG_OBSERVATION_DETAIL:-launchctl}")
        RIG_RESTART_FAILED=$((RIG_RESTART_FAILED + 1))
      fi
    fi
    printf '%s\n' "$row"
    RIG_RESTART_ROWS="${RIG_RESTART_ROWS}${row}"$'\n'
  done
}

rig_run_lifecycle_tasks() {
  local action dry_run index label provider binding supported executable native_status progress_scope
  local planned completed failed unavailable skipped supported_total exit_code preflight_status
  local rows row outcome_result outcome_detail summary preflight_executable
  local waiting outdated_ready outdated_executable verdict adapter_kind kind_value locator_value
  local detail row_type ver_from ver_to extra_kind extra_name extra_from extra_to extra_reason declared extra_rows
  local touched_tools before_state before_fingerprint effect

  action=$1
  dry_run=$2
  planned=0
  completed=0
  failed=0
  unavailable=0
  skipped=0
  waiting=0
  outdated_ready=0
  outdated_executable=
  RIG_UPGRADE_RECORDS=
  RIG_MAS_OUTDATED_STATE=
  RIG_MAS_OUTDATED_ROWS=
  touched_tools=$'\n'
  supported_total=0
  exit_code=0
  rig_progress_start "$action preflight" "${#RIG_LIFECYCLE_KEYS[@]}"
  index=0
  while [ "$index" -lt "${#RIG_LIFECYCLE_KEYS[@]}" ]; do
    label=${RIG_LIFECYCLE_LABELS[$index]}
    provider=${RIG_LIFECYCLE_PROVIDERS[$index]}
    rig_progress_begin "$provider:$label"
    if [ "${RIG_LIFECYCLE_SUPPORTED[$index]}" -eq 1 ]; then
      binding=${RIG_LIFECYCLE_BINDINGS[$index]}
      if [ "$action" = upgrade ] && [[ "$binding" != skill.* ]]; then
        rig_application_policy "${RIG_LIFECYCLE_TOOLS[$index]}" "$binding" "$provider" || return
        if [ -n "$RIG_APPLICATION_ERROR" ]; then
          RIG_LIFECYCLE_EXECUTABLES[$index]=-
          RIG_LIFECYCLE_DETAILS[$index]=$RIG_APPLICATION_ERROR
          index=$((index + 1))
          continue
        elif [ "$RIG_APPLICATION_POLICY" = self ]; then
          RIG_LIFECYCLE_EXECUTABLES[$index]=-
          RIG_LIFECYCLE_DETAILS[$index]=self-updating
          index=$((index + 1))
          continue
        elif rig_application_apply_skip "${RIG_LIFECYCLE_TOOLS[$index]}" "$binding" "$provider"; then
          RIG_LIFECYCLE_EXECUTABLES[$index]=-
          RIG_LIFECYCLE_DETAILS[$index]=$RIG_APPLICATION_SKIP_DETAIL
          index=$((index + 1))
          continue
        fi
      fi
      # A pinned skill stays at its declared version; `skills update` is not asked.
      if [ "$action" = upgrade ] && [[ "$binding" == skill.* ]] && rig_skill_pin "$binding" &&
        [ -n "$RIG_SKILL_VERSION" ]; then
        RIG_LIFECYCLE_EXECUTABLES[$index]=-
        RIG_LIFECYCLE_DETAILS[$index]=pinned:$RIG_SKILL_VERSION
        rig_progress_result skipped "$provider:$label"
        index=$((index + 1))
        continue
      fi
      RIG_LIFECYCLE_PREFLIGHT_DETAIL=
      RIG_LIFECYCLE_PREFLIGHT_SOFT=1
      rig_preflight_lifecycle_task "$action" "$provider" "$binding"
      preflight_status=$?
      RIG_LIFECYCLE_PREFLIGHT_SOFT=0
      case "$preflight_status" in
        0)
          # The predicate reads configuration, so keep the resolved executable
          # before anything else can overwrite RIG_VALUE.
          preflight_executable=$RIG_VALUE
          if [ "$RIG_UNATTENDED" -eq 1 ] && rig_lifecycle_requires_person "$provider" "$binding"; then
            # Only an application the App Store lists as outdated waits for a
            # person; a current one is not work, and a failed check is not a wait.
            RIG_LIFECYCLE_EXECUTABLES[$index]=-
            rig_get_value "$binding" locator || return 2
            rig_mas_verdict "$preflight_executable" "$RIG_VALUE"
            case "$RIG_MAS_VERDICT" in
              outdated) RIG_LIFECYCLE_DETAILS[$index]=interactive-required ;;
              current) RIG_LIFECYCLE_DETAILS[$index]=current ;;
              *) RIG_LIFECYCLE_DETAILS[$index]=outdated-check-failed ;;
            esac
            rig_progress_result skipped "$provider:$label"
          else
            RIG_LIFECYCLE_EXECUTABLES[$index]=$preflight_executable
            supported_total=$((supported_total + 1))
            rig_progress_result succeeded "$provider:$label"
          fi
          ;;
        1)
          RIG_LIFECYCLE_EXECUTABLES[$index]=-
          RIG_LIFECYCLE_DETAILS[$index]=${RIG_LIFECYCLE_PREFLIGHT_DETAIL:-preflight-failed}
          rig_progress_result skipped "$provider:$label"
          ;;
        *) return "$preflight_status" ;;
      esac
    else
      RIG_LIFECYCLE_EXECUTABLES[$index]=-
      rig_progress_result skipped "$provider:$label"
    fi
    index=$((index + 1))
  done
  rig_progress_finish
  RIG_OUTDATED_FORMULAE=
  RIG_OUTDATED_CASKS=
  RIG_OUTDATED_FORMULA_ROWS=
  RIG_OUTDATED_CASK_ROWS=
  if [ "$action" = upgrade ]; then
    index=0
    while [ "$index" -lt "${#RIG_LIFECYCLE_KEYS[@]}" ]; do
      if [ "${RIG_LIFECYCLE_EXECUTABLES[$index]-}" != - ] && [ -n "${RIG_LIFECYCLE_EXECUTABLES[$index]-}" ] &&
        [ -z "${RIG_LIFECYCLE_DETAILS[$index]-}" ] && rig_provider_adapter "${RIG_LIFECYCLE_PROVIDERS[$index]}" &&
        [ "$RIG_VALUE" = homebrew ]; then
        outdated_executable=${RIG_LIFECYCLE_EXECUTABLES[$index]}
        break
      fi
      index=$((index + 1))
    done
    if [ -n "$outdated_executable" ]; then
      rig_homebrew_outdated "$outdated_executable" && outdated_ready=1
    fi
  fi

  printf 'Profile: %s\nPlatform: %s\n' "$RIG_RESOLVED_PROFILE" "$RIG_RESOLVED_PLATFORM"
  printf 'Operation scope: declaration\n'
  printf 'TARGET\tPROVIDER\tRESULT\tDETAIL\n'
  rows=
  [ "$dry_run" -eq 1 ] || rig_progress_start "$action" "$supported_total" passthrough
  index=0
  while [ "$index" -lt "${#RIG_LIFECYCLE_KEYS[@]}" ]; do
    label=${RIG_LIFECYCLE_LABELS[$index]}
    provider=${RIG_LIFECYCLE_PROVIDERS[$index]}
    binding=${RIG_LIFECYCLE_BINDINGS[$index]}
    supported=${RIG_LIFECYCLE_SUPPORTED[$index]}
    executable=${RIG_LIFECYCLE_EXECUTABLES[$index]}
    detail=${RIG_LIFECYCLE_DETAILS[$index]-}
    row=
    ver_from=
    ver_to=
    # A self-updating cask that Homebrew lists as outdated is handled as an
    # ordinary cask, with the executable another Homebrew row resolved.
    if [ "$detail" = self-updating ] && rig_lifecycle_greedy_outdated "$action" "$provider" "$binding" "$outdated_ready"; then
      detail=
      executable=$outdated_executable
    fi
    if [ "$supported" -ne 1 ]; then
      row=$(printf '%s\t%s\tskipped\tunsupported-%s' "$label" "$provider" "$action")
      printf '%s\n' "$row"
      skipped=$((skipped + 1))
    elif [ "$detail" = self-updating ]; then
      row=$(printf '%s\t%s\tskipped\tself-updating' "$label" "$provider")
      printf '%s\n' "$row"
      skipped=$((skipped + 1))
    elif [[ "$detail" == pinned:* ]]; then
      row=$(printf '%s\t%s\tskipped\t%s' "$label" "$provider" "$detail")
      printf '%s\n' "$row"
      skipped=$((skipped + 1))
    elif [ "$detail" = current ]; then
      row=$(printf '%s\t%s\tskipped\tcurrent' "$label" "$provider")
      printf '%s\n' "$row"
      skipped=$((skipped + 1))
    elif [ -n "$detail" ]; then
      row=$(printf '%s\t%s\tunavailable\t%s' "$label" "$provider" "$detail")
      printf '%s\n' "$row"
      unavailable=$((unavailable + 1))
      exit_code=1
    elif verdict=$(rig_lifecycle_homebrew_row_verdict "$action" "$provider" "$binding" "$executable" "$outdated_ready"); [ -n "$verdict" ]; then
      case "$verdict" in
        current)
          row=$(printf '%s\t%s\tskipped\tcurrent' "$label" "$provider")
          skipped=$((skipped + 1)) ;;
        waiting:*)
          row=$(printf '%s\t%s\twaiting\t%s' "$label" "$provider" "${verdict#waiting:}")
          waiting=$((waiting + 1)) ;;
        *)
          row=$(printf '%s\t%s\tunavailable\t%s' "$label" "$provider" "${verdict#unavailable:}")
          unavailable=$((unavailable + 1))
          exit_code=1 ;;
      esac
      printf '%s\n' "$row"
    elif [ "$dry_run" -eq 1 ]; then
      row=$(printf '%s\t%s\tplanned\t%s' "$label" "$provider" "$action")
      printf '%s\n' "$row"
      planned=$((planned + 1))
      touched_tools="${touched_tools}${RIG_LIFECYCLE_TOOLS[$index]}"$'\n'
    else
      progress_scope=declaration
      rig_progress_begin "$provider:$label" "$progress_scope"
      rig_upgrade_fingerprint "$provider" "$binding"
      before_state=$RIG_UPGRADE_FINGERPRINT_STATE
      before_fingerprint=$RIG_UPGRADE_FINGERPRINT
      # Standard-input questions receive EOF in an unattended invocation.
      # Native programs may still use a terminal or another authentication surface.
      if [ "$RIG_UNATTENDED" -eq 1 ]; then
        rig_execute_lifecycle_task "$action" "$provider" "$binding" "$executable" </dev/null
      else
        rig_execute_lifecycle_task "$action" "$provider" "$binding" "$executable"
      fi
      native_status=$?
      effect=completed
      if [ "$native_status" -eq 0 ]; then
        # A zero exit counts as completed only when something changed, or when
        # the provider gives no structured signal to tell.
        rig_upgrade_fingerprint "$provider" "$binding"
        case "$before_state:$RIG_UPGRADE_FINGERPRINT_STATE" in
          *:absent) effect=not-installed ;;
          present:present) [ "$before_fingerprint" != "$RIG_UPGRADE_FINGERPRINT" ] || effect=current ;;
        esac
      fi
      if [ "$native_status" -eq 0 ] && [ "$effect" = current ]; then
        row=$(printf '%s\t%s\tskipped\tcurrent' "$label" "$provider")
        printf '%s\n' "$row"
        skipped=$((skipped + 1))
        rig_progress_result skipped "$provider:$label" "$progress_scope"
      elif [ "$native_status" -eq 0 ] && [ "$effect" = not-installed ]; then
        row=$(printf '%s\t%s\tfailed\tnot-installed' "$label" "$provider")
        printf '%s\n' "$row"
        failed=$((failed + 1))
        exit_code=1
        rig_progress_result failed "$provider:$label" "$progress_scope"
      elif [ "$native_status" -eq 0 ]; then
        row=$(printf '%s\t%s\tcompleted\t%s' "$label" "$provider" "$action")
        printf '%s\n' "$row"
        completed=$((completed + 1))
        rig_progress_result succeeded "$provider:$label" "$progress_scope"
      else
        row=$(printf '%s\t%s\tfailed\texit:%s' "$label" "$provider" "$native_status")
        printf '%s\n' "$row"
        failed=$((failed + 1))
        exit_code=1
        rig_progress_result failed "$provider:$label" "$progress_scope"
      fi
    fi
    if [ "$RIG_UNATTENDED" -eq 1 ] && [ -n "$row" ]; then
      rows="${rows}${row}"$'\n'
    fi
    if [ "$action" = upgrade ] && [ -n "$row" ]; then
      rig_lifecycle_row_type "$provider" "$binding"
      row_type=$RIG_ROW_TYPE
      case "$row_type" in
        formula|cask) rig_homebrew_versions "$row_type" "$label"; ver_from=$RIG_VER_FROM; ver_to=$RIG_VER_TO ;;
        mas)
          if rig_get_value "$binding" locator; then
            rig_mas_versions "$RIG_VALUE"; ver_from=$RIG_VER_FROM; ver_to=$RIG_VER_TO
          fi ;;
      esac
      # An App Store row waits only when the App Store lists it as outdated; one
      # that is missing or whose check failed is reported but is not a wait.
      if [ "$row_type" = mas ] && [ "$detail" != interactive-required ] && [[ "$row" == *$'\tunavailable\t'* ]]; then
        index=$((index + 1))
        continue
      fi
      rig_record_upgrade_row "$row" "$row_type" "$ver_from" "$ver_to"
    fi
    index=$((index + 1))
  done
  # Outdated Homebrew formulae and casks nobody declared (dependencies others pulled
  # in, and apps installed by hand through Homebrew) are upgraded the same way:
  # never under an open app, never through a password prompt, never a cleanup.
  if [ "$action" = upgrade ] && [ "$outdated_ready" -eq 1 ]; then
    rig_lifecycle_declared_homebrew
    declared=$RIG_DECLARED_HOMEBREW
    for extra_kind in formula cask; do
      if [ "$extra_kind" = cask ]; then extra_rows=$RIG_OUTDATED_CASK_ROWS; else extra_rows=$RIG_OUTDATED_FORMULA_ROWS; fi
      while IFS=$'\t' read -r extra_name extra_from extra_to; do
        [ -n "$extra_name" ] || continue
        extra_name=${extra_name##*/}
        case $'\n'"$declared" in *$'\n'"$extra_kind:$extra_name"$'\n'*) continue ;; esac
        extra_reason=
        [ "$extra_kind" != cask ] || extra_reason=$(rig_cask_waiting_reason "$outdated_executable" "$extra_name")
        if [ -n "$extra_reason" ]; then
          row=$(printf '%s\thomebrew\twaiting\t%s' "$extra_name" "$extra_reason")
          printf '%s\n' "$row"
          waiting=$((waiting + 1))
        elif [ "$dry_run" -eq 1 ]; then
          row=$(printf '%s\thomebrew\tplanned\tupgrade-undeclared' "$extra_name")
          printf '%s\n' "$row"
          planned=$((planned + 1))
        else
          progress_scope=declaration
          rig_progress_begin "homebrew:$extra_name" "$progress_scope"
          if [ "$RIG_UNATTENDED" -eq 1 ]; then
            "$outdated_executable" upgrade "--$extra_kind" "$extra_name" </dev/null 1>&2
          else
            "$outdated_executable" upgrade "--$extra_kind" "$extra_name" 1>&2
          fi
          native_status=$?
          if [ "$native_status" -eq 0 ]; then
            row=$(printf '%s\thomebrew\tcompleted\tupgrade-undeclared' "$extra_name")
            printf '%s\n' "$row"
            completed=$((completed + 1))
            rig_progress_result succeeded "homebrew:$extra_name" "$progress_scope"
          else
            row=$(printf '%s\thomebrew\tfailed\texit:%s' "$extra_name" "$native_status")
            printf '%s\n' "$row"
            failed=$((failed + 1))
            exit_code=1
            rig_progress_result failed "homebrew:$extra_name" "$progress_scope"
          fi
        fi
        if [ "$RIG_UNATTENDED" -eq 1 ]; then
          rows="${rows}${row}"$'\n'
        fi
        rig_record_upgrade_row "$row" "$extra_kind" "$extra_from" "$extra_to"
      done <<< "$extra_rows"
    done
  fi
  if [ "$action" = upgrade ]; then
    rig_lifecycle_restart_services "$dry_run" "$touched_tools" || return
    planned=$((planned + RIG_RESTART_PLANNED))
    completed=$((completed + RIG_RESTART_COMPLETED))
    failed=$((failed + RIG_RESTART_FAILED))
    [ "$RIG_RESTART_FAILED" -eq 0 ] || exit_code=1
    [ "$RIG_UNATTENDED" -eq 0 ] || rows="${rows}${RIG_RESTART_ROWS}"
  fi
  rig_progress_finish
  if [ "$action" = upgrade ]; then
    rig_build_upgrade_json
    RIG_OUTCOME_UPGRADE="${RIG_UPGRADE_WAITING_JSON//$'\n    '/}"$'\035'"${RIG_UPGRADE_COMPLETED_JSON//$'\n    '/}"
  fi
  summary="planned=$planned completed=$completed failed=$failed unavailable=$unavailable skipped=$skipped waiting=$waiting"
  printf 'Summary: %s\n' "$summary"
  if [ "$exit_code" -eq 0 ]; then
    outcome_result=succeeded
    outcome_detail="planned=$planned completed=$completed skipped=$skipped waiting=$waiting"
  else
    outcome_result=incomplete
    outcome_detail="planned=$planned completed=$completed failed=$failed unavailable=$unavailable"
  fi
  rig_outcome_note "$outcome_result" "$outcome_detail"
  if [ "$RIG_UNATTENDED" -eq 1 ] && [ "$dry_run" -ne 1 ]; then
    rig_write_last_run_report "$action" "$exit_code" "$outcome_result" \
      "$outcome_detail" "$summary" "${rows%$'\n'}"
  fi
  if [ "$action" = upgrade ] && [ "$dry_run" -ne 1 ]; then
    rig_write_last_upgrade_json "$exit_code" "$outcome_result" \
      "\"planned\": $planned, \"completed\": $completed, \"waiting\": $waiting, \"failed\": $failed, \"unavailable\": $unavailable, \"skipped\": $skipped"
  fi
  return "$exit_code"
}

rig_command_lifecycle_impl() {
  local action profile dry_run profile_seen dry_run_seen unattended_seen usage
  local operation_acquired status

  action=$1
  shift
  profile=
  dry_run=0
  profile_seen=0
  dry_run_seen=0
  unattended_seen=0
  RIG_UNATTENDED=0
  usage=$(rig_command_usage "$action")
  usage="usage: ${usage#Usage: }"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help)
        [ "$#" -eq 1 ] || { syntax_error "$usage"; return; }
        rig_command_help "$action"
        return
        ;;
      --profile)
        if [ "$profile_seen" -ne 0 ] || [ "$#" -lt 2 ] || [ -z "$2" ]; then
          syntax_error "$usage"
          return
        fi
        profile=$2
        profile_seen=1
        shift 2
        ;;
      --dry-run)
        if [ "$dry_run_seen" -ne 0 ]; then
          syntax_error "$usage"
          return
        fi
        dry_run=1
        dry_run_seen=1
        shift
        ;;
      --unattended)
        if [ "$unattended_seen" -ne 0 ]; then
          syntax_error "$usage"
          return
        fi
        RIG_UNATTENDED=1
        unattended_seen=1
        shift
        ;;
      *) syntax_error "$usage"; return ;;
    esac
  done
  rig_resolve_operational_plan "$profile" || return
  [ "$RIG_RESOLVED_PROFILE_KIND" = complete ] ||
    rig_fail "profile '$RIG_RESOLVED_PROFILE' is a non-appliable view" || return
  operation_acquired=0
  if [ "$dry_run" -eq 0 ]; then
    if rig_acquire_operation_lock \
      "$RIG_RESOLVED_PLATFORM" "$RIG_RESOLVED_PROFILE" "$action"; then
      operation_acquired=$RIG_OPERATION_LOCK_ACQUIRED
    else
      status=$?
      # A wrapper reading the report must see why nothing ran this time.
      if [ "$RIG_UNATTENDED" -eq 1 ] && [ -n "$RIG_LOCK_CONTENTION" ]; then
        rig_write_last_run_report "$action" "$status" failed \
          "operation-lock=$RIG_LOCK_CONTENTION owner=$RIG_LOCK_CONTENTION_COMMAND" \
          'planned=0 completed=0 failed=0 unavailable=0 skipped=0' ''
      fi
      return "$status"
    fi
  fi
  rig_collect_lifecycle_tasks "$action" || return
  if rig_run_lifecycle_tasks "$action" "$dry_run"; then
    status=0
  else
    status=$?
  fi
  if [ "$operation_acquired" -eq 1 ]; then
    rig_release_operation_lock || return
    trap - EXIT HUP INT TERM
  fi
  return "$status"
}

rig_command_lifecycle() {
  rig_buffer_mutation_report "$1" rig_command_lifecycle_impl "$@"
}
