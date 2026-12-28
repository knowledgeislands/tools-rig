# rig-module: 22-observation
# shellcheck shell=bash
# Cross-module state is intentionally consumed by later assembled modules.
# shellcheck disable=SC2004,SC2034,SC2094

rig_observe_resource_plan() {
  local index section_name state detail

  RIG_RESOURCE_PLAN_RESULTS=()
  RIG_RESOURCE_PLAN_DETAILS=()
  RIG_RESOURCE_PLAN_STATES=()
  rig_progress_start 'resource observation' "${#RIG_RESOURCE_PLAN_SECTIONS[@]}"
  index=0
  while [ "$index" -lt "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" ]; do
    section_name=${RIG_RESOURCE_PLAN_SECTIONS[$index]}
    rig_progress_begin "$section_name"
    if rig_resource_blocker "$section_name"; then
      state=unknown
      detail=blocked-by:$RIG_VALUE
      rig_progress_result skipped "$section_name"
    else
      rig_observe_resource "$section_name" || return
      state=$RIG_OBSERVATION
      detail=$RIG_OBSERVATION_DETAIL
      case "$state" in
        unknown|unavailable) rig_progress_result failed "$section_name" ;;
        *) rig_progress_result succeeded "$section_name" ;;
      esac
    fi
    RIG_RESOURCE_PLAN_STATES[$index]=$state
    RIG_RESOURCE_PLAN_DETAILS[$index]=$detail
    case "$state" in
      present) RIG_RESOURCE_PLAN_RESULTS[$index]=observed ;;
      *) RIG_RESOURCE_PLAN_RESULTS[$index]=failed ;;
    esac
    index=$((index + 1))
  done
  rig_progress_finish
}

# Where macOS keeps the tools Rig observes with when PATH does not name them;
# a launchd or cron PATH often stops at /bin. RIG_NATIVE_TOOL_DIRS replaces
# the list, so a fixture can stand a stub in for the real system directory.
RIG_NATIVE_TOOL_DIRS_DEFAULT=/usr/sbin:/sbin:/usr/bin:/bin

# Resolve a native tool by name: the explicit RIG_*_COMMAND override given as
# $2, which must be executable; then PATH; then the fixed system directories.
rig_native_command() {
  local tool override dirs dir
  tool=$1
  override=$2
  if [ -n "$override" ]; then
    [ -x "$override" ] || return 1
    RIG_VALUE=$override
    return 0
  fi
  if RIG_VALUE=$(command -v "$tool" 2>/dev/null) && [ -n "$RIG_VALUE" ]; then
    return 0
  fi
  dirs=${RIG_NATIVE_TOOL_DIRS:-$RIG_NATIVE_TOOL_DIRS_DEFAULT}
  local IFS=:
  for dir in $dirs; do
    [ -n "$dir" ] && [ -x "$dir/$tool" ] || continue
    RIG_VALUE=$dir/$tool
    return 0
  done
  RIG_VALUE=
  return 1
}

rig_lsof_command() {
  rig_native_command lsof "${RIG_LSOF_COMMAND:-}"
}

rig_ps_command() {
  rig_native_command ps "${RIG_PS_COMMAND:-}"
}

rig_load_listener_argvs() {
  local command output line pid argv listener_index

  RIG_LISTENER_ARGVS=()
  listener_index=0
  while [ "$listener_index" -lt "${#RIG_LISTENER_PIDS[@]}" ]; do
    RIG_LISTENER_ARGVS[${#RIG_LISTENER_ARGVS[@]}]=
    listener_index=$((listener_index + 1))
  done

  rig_ps_command || return 0
  command=$RIG_VALUE
  output=$("$command" -axo pid=,command= 2>/dev/null) || return 0

  while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*([0-9]+)[[:space:]]+(.+)$ ]]; then
      pid=${BASH_REMATCH[1]}
      argv=${BASH_REMATCH[2]}
      listener_index=0
      while [ "$listener_index" -lt "${#RIG_LISTENER_PIDS[@]}" ]; do
        if [ "${RIG_LISTENER_PIDS[$listener_index]}" = "$pid" ]; then
          RIG_LISTENER_ARGVS[$listener_index]=$argv
        fi
        listener_index=$((listener_index + 1))
      done
    fi
  done <<< "$output"
}

rig_listener_scope() {
  local endpoint address port

  endpoint=$1
  endpoint=${endpoint% (LISTEN)}
  port=${endpoint##*:}
  case "$port" in ''|*[!0-9]*) return 1 ;; esac
  address=${endpoint%:*}
  case "$address" in
    127.*|localhost|'[::1]'|::1) RIG_VALUE=loopback ;;
    *) RIG_VALUE='all-interfaces' ;;
  esac
  RIG_LISTENER_NUMBER=$port
}

rig_load_listeners() {
  local platform command output rc line pid process parsed malformed

  [ "$RIG_LISTENER_OBSERVATION_AVAILABLE" -eq 0 ] || return 0
  RIG_LISTENER_PORTS=()
  RIG_LISTENER_SCOPES=()
  RIG_LISTENER_COMMANDS=()
  RIG_LISTENER_PIDS=()
  RIG_LISTENER_ARGVS=()
  platform=$RIG_RESOLVED_PLATFORM
  [ "$platform" = macos ] || { RIG_LISTENER_OBSERVATION_AVAILABLE=-1; return 0; }
  if ! rig_lsof_command; then
    # Name the tool, so a minimal PATH or a missing lsof is told apart from a failed run.
    RIG_LISTENER_OBSERVATION_AVAILABLE=-1
    RIG_LISTENER_OBSERVATION_DETAIL=lsof-missing
    return 0
  fi
  command=$RIG_VALUE
  output=$("$command" -nP -iTCP -sTCP:LISTEN -Fpcn 2>/dev/null)
  rc=$?
  if [ "$rc" -ne 0 ]; then
    RIG_LISTENER_OBSERVATION_AVAILABLE=-1
    return 0
  fi
  pid=
  process=
  parsed=0
  malformed=0
  while IFS= read -r line; do
    case "$line" in
      p*) pid=${line#p}; process= ;;
      c*) process=${line#c} ;;
      n*)
        if rig_listener_scope "${line#n}"; then
          RIG_LISTENER_PORTS[${#RIG_LISTENER_PORTS[@]}]=$RIG_LISTENER_NUMBER
          RIG_LISTENER_SCOPES[${#RIG_LISTENER_SCOPES[@]}]=$RIG_VALUE
          RIG_LISTENER_COMMANDS[${#RIG_LISTENER_COMMANDS[@]}]=$process
          RIG_LISTENER_PIDS[${#RIG_LISTENER_PIDS[@]}]=$pid
          parsed=$((parsed + 1))
        else
          malformed=1
        fi
        ;;
    esac
  done <<< "$output"
  if [ "$malformed" -eq 1 ]; then
    RIG_LISTENER_OBSERVATION_AVAILABLE=-1
    RIG_LISTENER_PORTS=()
    RIG_LISTENER_SCOPES=()
    RIG_LISTENER_COMMANDS=()
    RIG_LISTENER_PIDS=()
    return 0
  fi
  rig_load_listener_argvs
  RIG_LISTENER_OBSERVATION_AVAILABLE=1
}

rig_expected_owner_identity() {
  local owner kind id section_name section_index field_index field_end value index binding

  owner=$1
  kind=${owner%%:*}
  id=${owner#*:}
  RIG_OWNER_MODULES=
  case "$kind" in
    service|scheduled-job)
      section_name=$kind.$id
      rig_section_index "$section_name" || return 1
      section_index=$RIG_INDEX
      field_index=${RIG_SECTION_FIELD_STARTS[$section_index]}
      field_end=${RIG_SECTION_FIELD_ENDS[$section_index]}
      while [ "$field_index" -lt "$field_end" ]; do
        if [ "${RIG_FIELD_KEYS[$field_index]}" = program ]; then
          value=${RIG_FIELD_VALUES[$field_index]}
          rig_expand_home_value "$value" || return 1
          RIG_OWNER_IDENTITY=$RIG_VALUE
          RIG_OWNER_COMMAND=${RIG_VALUE##*/}
          return 0
        fi
        field_index=$((field_index + 1))
      done
      ;;
    tool)
      index=0
      while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
        if [ "${RIG_PLAN_TOOLS[$index]}" = "$id" ]; then
          binding=${RIG_PLAN_BINDINGS[$index]}
          if [ -n "$binding" ] && rig_get_value "$binding" locator; then
            value=$RIG_VALUE
            value=${value%%\[*}
            value=${value##*/}
            value=${value##*:}
            RIG_OWNER_IDENTITY=$value
            RIG_OWNER_COMMAND=$value
            RIG_OWNER_MODULES="$id ${value//-/_}"
            return 0
          fi
          break
        fi
        index=$((index + 1))
      done
      RIG_OWNER_IDENTITY=$id
      RIG_OWNER_COMMAND=$id
      RIG_OWNER_MODULES="$id ${id//-/_}"
      return 0
      ;;
  esac
  return 1
}

# Fold ASCII capitals to lower case through RIG_VALUE; Bash 3.2 has no ${VAR,,}.
rig_owner_fold_case() {
  local value index uppercase=ABCDEFGHIJKLMNOPQRSTUVWXYZ lowercase=abcdefghijklmnopqrstuvwxyz LC_ALL=C

  value=$1
  index=0
  while [ "$index" -lt 26 ]; do
    value=${value//"${uppercase:$index:1}"/"${lowercase:$index:1}"}
    index=$((index + 1))
  done
  RIG_VALUE=$value
}

# A tool owner also matches an interpreter entry point, `-m MODULE[.sub]`, whose top-level
# module is the tool identifier or its distribution name with hyphens as underscores.
# The executable name is compared without regard to case, because a macOS application
# runs as a capitalised bundle executable, such as Orca.app/Contents/MacOS/Orca for
# tool:orca; module names keep their exact case.
rig_owner_matches_listener() {
  local argv process identity command modules module folded_argv folded_identity

  argv=$1
  process=$2
  identity=$3
  command=$4
  modules=${5:-}
  if [ -n "$argv" ]; then
    rig_owner_fold_case "$argv"
    folded_argv=$RIG_VALUE
    rig_owner_fold_case "$identity"
    folded_identity=$RIG_VALUE
    case "$folded_argv" in
      "$folded_identity"|"$folded_identity "*|*" $folded_identity"|*" $folded_identity "*|*"/$folded_identity/"*|*"/$folded_identity"|*"/$folded_identity "*) return 0 ;;
    esac
    for module in $modules; do
      case "$argv" in
        *" -m $module"|*" -m $module "*|*" -m $module."*) return 0 ;;
      esac
    done
    return 1
  fi

  [ -n "$process" ] || return 1
  rig_owner_fold_case "$process"
  process=$RIG_VALUE
  rig_owner_fold_case "$command"
  [ "$process" = "$RIG_VALUE" ]
}

rig_observe_ports() {
  local index port section_name number expected_scope mode owner expected_identity expected_command expected_modules
  local listener_index found actual_scope observed_command observed_argv foreign_command
  local owner_match owner_foreign owner_unverified
  local state detail

  RIG_PORT_STATES=()
  RIG_PORT_DETAILS=()
  rig_load_listeners || return
  rig_progress_start 'port observation' "${#RIG_SELECTED_PORTS[@]}"
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_PORTS[@]}" ]; do
    port=${RIG_SELECTED_PORTS[$index]}
    section_name=port.$port
    rig_progress_begin "$section_name"
    if [ "$RIG_LISTENER_OBSERVATION_AVAILABLE" -ne 1 ]; then
      RIG_PORT_STATES[$index]=unavailable
      RIG_PORT_DETAILS[$index]=$([ "$RIG_RESOLVED_PLATFORM" = macos ] && printf '%s' "$RIG_LISTENER_OBSERVATION_DETAIL" || printf unsupported-platform)
      rig_progress_result succeeded "$section_name"
      index=$((index + 1))
      continue
    fi
    rig_get_value "$section_name" port || return 2
    number=$RIG_VALUE
    rig_get_value "$section_name" scope || return 2
    expected_scope=$RIG_VALUE
    rig_get_value "$section_name" mode || return 2
    mode=$RIG_VALUE
    rig_get_value "$section_name" owner || return 2
    owner=$RIG_VALUE
    rig_expected_owner_identity "$owner" || return 2
    expected_identity=$RIG_OWNER_IDENTITY
    expected_command=$RIG_OWNER_COMMAND
    expected_modules=$RIG_OWNER_MODULES
    found=0
    actual_scope=loopback
    observed_command=
    observed_argv=
    foreign_command=
    owner_match=0
    owner_foreign=0
    owner_unverified=0
    listener_index=0
    while [ "$listener_index" -lt "${#RIG_LISTENER_PORTS[@]}" ]; do
      if [ "${RIG_LISTENER_PORTS[$listener_index]}" = "$number" ]; then
        found=$((found + 1))
        [ "${RIG_LISTENER_SCOPES[$listener_index]}" != all-interfaces ] || actual_scope='all-interfaces'
        observed_command=${RIG_LISTENER_COMMANDS[$listener_index]}
        observed_argv=${RIG_LISTENER_ARGVS[$listener_index]}
        if rig_owner_matches_listener "$observed_argv" "$observed_command" "$expected_identity" "$expected_command" "$expected_modules"; then
          owner_match=$((owner_match + 1))
        elif [ -n "$observed_argv" ]; then
          owner_foreign=$((owner_foreign + 1))
          [ -n "$foreign_command" ] || foreign_command=${observed_command:--}
        else
          owner_unverified=$((owner_unverified + 1))
        fi
      fi
      listener_index=$((listener_index + 1))
    done
    if [ "$found" -eq 0 ]; then
      if [ "$mode" = required ]; then
        state=missing
        detail=not-listening
      else
        state=present
        detail=available:$mode
      fi
    elif [ "$actual_scope" != "$expected_scope" ]; then
      state=drifted
      detail="scope:$actual_scope;expected:$expected_scope"
    elif [ "$owner_foreign" -gt 0 ] && [ "$owner_match" -gt 0 ]; then
      state=conflicting
      detail=multiple-owners
    elif [ "$owner_foreign" -gt 0 ]; then
      state=conflicting
      detail="owner:${foreign_command:--};expected:$expected_command"
    elif [ "$owner_unverified" -gt 0 ]; then
      if [ "$mode" = allocated ]; then
        state=present
        detail='occupied:owner-unverified'
      else
        state=unknown
        detail='owner-unavailable'
      fi
    else
      state=present
      detail="listening:$actual_scope;owner:$expected_command"
    fi
    RIG_PORT_STATES[$index]=$state
    RIG_PORT_DETAILS[$index]=$detail
    rig_progress_result succeeded "$section_name"
    index=$((index + 1))
  done
  rig_progress_finish
}

rig_print_port_status() {
  local index port section_name number mode owner state detail unhealthy problems

  problems=${1:-0}
  rig_table_reset
  rig_table_add_column PORT 16 end keep
  rig_table_add_column NUMBER 6
  rig_table_add_column PROTOCOL 8
  rig_table_add_column MODE 10
  rig_table_add_column OWNER 16 end keep
  rig_table_add_column STATE 12
  rig_table_add_column DETAIL 40
  unhealthy=0
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_PORTS[@]}" ]; do
    port=${RIG_SELECTED_PORTS[$index]}
    section_name=port.$port
    rig_get_value "$section_name" port || return 2
    number=$RIG_VALUE
    rig_get_value "$section_name" mode || return 2
    mode=$RIG_VALUE
    rig_get_value "$section_name" owner || return 2
    owner=$RIG_VALUE
    state=${RIG_PORT_STATES[$index]}
    detail=${RIG_PORT_DETAILS[$index]}
    [ "$state" = present ] || unhealthy=$((unhealthy + 1))
    if [ "$problems" -eq 0 ] || [ "$state" != present ]; then
      rig_table_add_row "$port" "$number" tcp "$mode" "$owner" "$state" "$detail" || return 2
    fi
    index=$((index + 1))
  done
  if [ "$problems" -eq 0 ] || [ "$RIG_TABLE_ROW_COUNT" -gt 0 ]; then
    printf '\n'
    rig_table_print
    printf 'Port summary: selected=%s unhealthy=%s\n' \
      "${#RIG_SELECTED_PORTS[@]}" "$unhealthy"
  fi
  RIG_COUNT=$unhealthy
}

rig_port_number_declared() {
  local number index section_name

  number=$1
  index=0
  while [ "$index" -lt "${#RIG_SECTION_NAMES[@]}" ]; do
    if [ "${RIG_SECTION_TYPES[$index]}" = port ]; then
      section_name=${RIG_SECTION_NAMES[$index]}
      if rig_get_value "$section_name" port && [ "$RIG_VALUE" = "$number" ]; then
        return 0
      fi
    fi
    index=$((index + 1))
  done
  return 1
}

rig_print_unmanaged_listeners() {
  local index number row previous port scope command pid count

  rig_load_listeners || return
  printf '\n'
  rig_table_reset
  rig_table_add_column LISTENER 14 end keep
  rig_table_add_column PROTOCOL 8
  rig_table_add_column SCOPE 18
  rig_table_add_column STATE 12
  rig_table_add_column DETAIL 60
  if [ "$RIG_LISTENER_OBSERVATION_AVAILABLE" -ne 1 ]; then
    rig_table_add_row - tcp - unavailable \
      "$([ "$RIG_RESOLVED_PLATFORM" = macos ] && printf '%s' "$RIG_LISTENER_OBSERVATION_DETAIL" || printf unsupported-platform)" || return 2
    rig_table_print
    printf 'Unmanaged listeners: unavailable\n'
    return 0
  fi
  RIG_QUERY_ITEMS=()
  index=0
  while [ "$index" -lt "${#RIG_LISTENER_PORTS[@]}" ]; do
    number=${RIG_LISTENER_PORTS[$index]}
    if ! rig_port_number_declared "$number"; then
      RIG_QUERY_ITEMS[${#RIG_QUERY_ITEMS[@]}]="$number"$'\t'"${RIG_LISTENER_SCOPES[$index]}"$'\t'"${RIG_LISTENER_COMMANDS[$index]}"$'\t'"${RIG_LISTENER_PIDS[$index]}"
    fi
    index=$((index + 1))
  done
  rig_sort_query_items
  count=0
  previous=
  for row in "${RIG_QUERY_ITEMS[@]+"${RIG_QUERY_ITEMS[@]}"}"; do
    # One process listening on both the IPv4 and the IPv6 socket of a port
    # renders an identical row, so reporting it twice would inflate the count
    # rather than name a second listener.
    [ "$row" != "$previous" ] || continue
    previous=$row
    port=${row%%$'\t'*}
    row=${row#*$'\t'}
    scope=${row%%$'\t'*}
    row=${row#*$'\t'}
    command=${row%%$'\t'*}
    pid=${row#*$'\t'}
    rig_table_add_row "$port" tcp "$scope" unmanaged \
      "owner:${command:--};pid:${pid:--}" || return 2
    count=$((count + 1))
  done
  rig_table_print
  printf 'Unmanaged listeners: %s\n' "$count"
}

rig_print_resource_status() {
  local index section_name section_index kind id provider state detail unhealthy
  local problems

  problems=${1:-0}
  unhealthy=0
  rig_table_reset
  rig_table_add_column RESOURCE 26 end keep
  rig_table_add_column KIND 14
  rig_table_add_column PROVIDER 18 end keep
  rig_table_add_column STATE 12
  rig_table_add_column DETAIL 42
  index=0
  while [ "$index" -lt "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" ]; do
    section_name=${RIG_RESOURCE_PLAN_SECTIONS[$index]}
    rig_section_index "$section_name" || return 2
    section_index=$RIG_INDEX
    kind=${RIG_SECTION_TYPES[$section_index]}
    id=${RIG_SECTION_IDS[$section_index]}
    rig_get_value "$section_name" provider || return 2
    provider=$RIG_VALUE
    state=${RIG_RESOURCE_PLAN_STATES[$index]}
    detail=${RIG_RESOURCE_PLAN_DETAILS[$index]}
    [ "$state" = present ] || unhealthy=$((unhealthy + 1))
    if [ "$problems" -eq 0 ] || [ "$state" != present ]; then
      rig_table_add_row "$id" "$kind" "$provider" "$state" "$detail" || return 2
    fi
    index=$((index + 1))
  done
  index=0
  while [ "$index" -lt "${#RIG_STALE_RESOURCE_IDS[@]}" ]; do
    rig_table_add_row \
      "${RIG_STALE_RESOURCE_IDS[$index]}" \
      "${RIG_STALE_RESOURCE_KINDS[$index]}" \
      "${RIG_STALE_RESOURCE_PROVIDERS[$index]}" \
      drifted \
      "retire-pending:${RIG_STALE_RESOURCE_LOCATORS[$index]}" || return 2
    unhealthy=$((unhealthy + 1))
    index=$((index + 1))
  done
  if [ "$problems" -eq 0 ] || [ "$RIG_TABLE_ROW_COUNT" -gt 0 ]; then
    printf '\n'
    rig_table_print
    printf 'Resource summary: selected=%s retire-pending=%s unhealthy=%s\n' \
      "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" "${#RIG_STALE_RESOURCE_IDS[@]}" "$unhealthy"
  fi
  RIG_COUNT=$unhealthy
}

rig_skill_runtime_path() {
  local runtime skill

  runtime=$1
  skill=$2
  [ -n "${HOME:-}" ] || return 1
  case "$runtime" in
    agents) RIG_VALUE=$HOME/.agents/skills/$skill ;;
    claude-code) RIG_VALUE=$HOME/.claude/skills/$skill ;;
    codex) RIG_VALUE=$HOME/.codex/skills/$skill ;;
    github-copilot) RIG_VALUE=$HOME/.copilot/skills/$skill ;;
    warp) RIG_VALUE=$HOME/.warp/skills/$skill ;;
    zed) RIG_VALUE=${XDG_CONFIG_HOME:-$HOME/.config}/zed/skills/$skill ;;
    *) return 1 ;;
  esac
}

rig_skill_source_name() {
  local skill
  skill=$1
  if rig_get_value "skill.$skill" source-skill; then return 0; fi
  RIG_VALUE=$skill
}

rig_skills_cli_load_inventory() {
  local executable version name_re source_re agents_re text index character escaped quoted depth object name source agents

  [ "$RIG_SKILLS_INVENTORY_LOADED" -eq 0 ] || return 0
  RIG_SKILLS_INVENTORY_LOADED=1
  RIG_SKILLS_INVENTORY_STATUS=unavailable
  RIG_SKILLS_INVENTORY_DETAIL='inventory-unavailable'
  rig_provider_executable skills-cli skills-cli skill || return 0
  executable=$RIG_VALUE
  rig_executable_available "$executable" || { RIG_SKILLS_INVENTORY_DETAIL='executable-unavailable'; return 0; }
  version=$("$executable" --version 2>/dev/null) || { RIG_SKILLS_INVENTORY_DETAIL='version-unavailable'; return 0; }
  case "$version" in 1.*|skills\ 1.*) ;; *) RIG_SKILLS_INVENTORY_DETAIL=unsupported-version; return 0 ;; esac
  RIG_INVOKE_ARGUMENTS=(list --global --json)
  rig_capture_invocation "$executable"
  [ "$RIG_NATIVE_STATUS" -eq 0 ] || { RIG_SKILLS_INVENTORY_DETAIL=exit:$RIG_NATIVE_STATUS; return 0; }
  text=$RIG_CAPTURED_OUTPUT
  case "$text" in \[*\]) ;; *) RIG_SKILLS_INVENTORY_DETAIL='malformed-json'; return 0 ;; esac
  name_re='"name"[[:space:]]*:[[:space:]]*"([^"\\]*)"'
  source_re='"source"[[:space:]]*:[[:space:]]*"([^"\\]*)"'
  agents_re='"agents"[[:space:]]*:[[:space:]]*\[([^]]*)\]'
  index=0
  quoted=0
  escaped=0
  depth=0
  object=
  while [ "$index" -lt "${#text}" ]; do
    character=${text:$index:1}
    if [ "$depth" -gt 0 ]; then object=$object$character; fi
    if [ "$quoted" -eq 1 ]; then
      if [ "$escaped" -eq 1 ]; then
        escaped=0
      else
        case "$character" in
          \\) escaped=1 ;;
          '"') quoted=0 ;;
        esac
      fi
    else
      case "$character" in
        '"') quoted=1 ;;
        '{')
          depth=$((depth + 1))
          [ "$depth" -ne 1 ] || object='{'
          ;;
        '}')
          depth=$((depth - 1))
          [ "$depth" -ge 0 ] || { RIG_SKILLS_INVENTORY_DETAIL='malformed-json'; return 0; }
          if [ "$depth" -eq 0 ]; then
            [[ "$object" =~ $name_re ]] || { RIG_SKILLS_INVENTORY_DETAIL='malformed-json'; return 0; }
            name=${BASH_REMATCH[1]}
            source=
            [[ "$object" =~ $source_re ]] && source=${BASH_REMATCH[1]}
            agents=
            [[ "$object" =~ $agents_re ]] && agents=${BASH_REMATCH[1]}
            RIG_SKILLS_INVENTORY_NAMES[${#RIG_SKILLS_INVENTORY_NAMES[@]}]=$name
            RIG_SKILLS_INVENTORY_SOURCES[${#RIG_SKILLS_INVENTORY_SOURCES[@]}]=$source
            RIG_SKILLS_INVENTORY_AGENTS[${#RIG_SKILLS_INVENTORY_AGENTS[@]}]=$agents
            object=
          fi
          ;;
      esac
    fi
    index=$((index + 1))
  done
  if [ "$depth" -ne 0 ] || [ "$quoted" -ne 0 ]; then
    RIG_SKILLS_INVENTORY_DETAIL='malformed-json'
    return 0
  fi
  RIG_SKILLS_INVENTORY_STATUS=ok
  RIG_SKILLS_INVENTORY_DETAIL=-
}

# The Skills CLI keeps its global lock where its own getSkillLockPath puts it.
rig_skills_cli_lock_path() {
  if [ -n "${XDG_STATE_HOME:-}" ]; then
    RIG_VALUE=$XDG_STATE_HOME/skills/.skill-lock.json
    return 0
  fi
  [ -n "${HOME:-}" ] || return 1
  RIG_VALUE=$HOME/.agents/.skill-lock.json
}

# Read the installed ref of each global skill from the Skills CLI lock, bounded
# and without invoking anything. `skills list --json` reports no ref; the lock
# records `ref` only when an install named one. Each entry's raw text is kept
# too, so an upgrade can tell whether the Skills CLI changed it.
rig_skills_cli_load_lock() {
  local path size text index character quoted escaped depth token last_string key top object
  local in_skills entry ref ref_re version_re lock_version
  local -a names refs entries

  [ "$RIG_SKILLS_LOCK_LOADED" -eq 0 ] || return 0
  RIG_SKILLS_LOCK_LOADED=1
  RIG_SKILLS_LOCK_STATUS='lock-missing'
  rig_skills_cli_lock_path || return 0
  path=$RIG_VALUE
  [ -e "$path" ] || [ -L "$path" ] || return 0
  RIG_SKILLS_LOCK_STATUS='lock-unreadable'
  [ -f "$path" ] && [ -r "$path" ] || return 0
  size=$(wc -c <"$path" 2>/dev/null) || return 0
  size=${size//[[:space:]]/}
  case "$size" in ''|*[!0-9]*) return 0 ;; esac
  [ "$size" -le 1048576 ] || { RIG_SKILLS_LOCK_STATUS='lock-oversize'; return 0; }
  text=$(cat -- "$path" 2>/dev/null) || return 0
  RIG_SKILLS_LOCK_STATUS='lock-malformed'
  case "$text" in \{*\}) ;; *) return 0 ;; esac
  ref_re='"ref"[[:space:]]*:[[:space:]]*"([^"\\]*)"'
  version_re='"version"[[:space:]]*:[[:space:]]*([0-9]+)'
  names=()
  refs=()
  entries=()
  index=0
  quoted=0
  escaped=0
  depth=0
  token=
  last_string=
  key=
  top=
  object=
  in_skills=0
  while [ "$index" -lt "${#text}" ]; do
    character=${text:$index:1}
    if [ "$quoted" -eq 1 ]; then
      if [ "$escaped" -eq 1 ]; then
        escaped=0
        token=$token$character
      else
        case "$character" in
          \\) escaped=1; token=$token$character ;;
          '"') quoted=0; last_string=$token ;;
          *) token=$token$character ;;
        esac
      fi
    else
      case "$character" in
        '"') quoted=1; token= ;;
        :) key=$last_string ;;
        '{')
          depth=$((depth + 1))
          if [ "$depth" -eq 2 ] && [ "$in_skills" -eq 0 ] && [ "$key" = skills ]; then
            in_skills=1
          elif [ "$depth" -eq 3 ] && [ "$in_skills" -eq 1 ]; then
            entry=$key
            object=
          fi
          ;;
        '}')
          if [ "$depth" -eq 3 ] && [ "$in_skills" -eq 1 ]; then
            ref=
            [[ "$object" =~ $ref_re ]] && ref=${BASH_REMATCH[1]}
            names[${#names[@]}]=$entry
            refs[${#refs[@]}]=$ref
            entries[${#entries[@]}]=$object
          elif [ "$depth" -eq 2 ] && [ "$in_skills" -eq 1 ]; then
            in_skills=2
          fi
          depth=$((depth - 1))
          [ "$depth" -ge 0 ] || return 0
          ;;
      esac
    fi
    [ "$depth" -ne 1 ] || top=$top$character
    if [ "$depth" -ge 3 ] && [ "$in_skills" -eq 1 ]; then object=$object$character; fi
    index=$((index + 1))
  done
  [ "$depth" -eq 0 ] && [ "$quoted" -eq 0 ] && [ "$in_skills" -eq 2 ] || return 0
  [[ "$top" =~ $version_re ]] || return 0
  lock_version=${BASH_REMATCH[1]}
  [ "$lock_version" -ge 3 ] || { RIG_SKILLS_LOCK_STATUS='lock-unsupported'; return 0; }
  RIG_SKILLS_LOCK_NAMES=("${names[@]+"${names[@]}"}")
  RIG_SKILLS_LOCK_REFS=("${refs[@]+"${refs[@]}"}")
  RIG_SKILLS_LOCK_ENTRIES=("${entries[@]+"${entries[@]}"}")
  RIG_SKILLS_LOCK_STATUS=ok
}

rig_skill_runtime_display() {
  case "$1" in
    agents) RIG_VALUE=Agents ;;
    claude-code) RIG_VALUE='Claude Code' ;;
    codex) RIG_VALUE=Codex ;;
    github-copilot) RIG_VALUE='GitHub Copilot' ;;
    warp) RIG_VALUE=Warp ;;
    zed) RIG_VALUE=Zed ;;
    *) return 1 ;;
  esac
}

rig_observe_skill() {
  local skill section_name authority source source_skill index found observed_source agents runtime display target root canonical
  local version locked installed_ref

  skill=$1
  section_name=skill.$skill
  rig_get_value "$section_name" authority || return 2
  authority=$RIG_VALUE
  rig_skill_pin "$section_name" || return 2
  source=$RIG_SKILL_SOURCE
  version=$RIG_SKILL_VERSION
  rig_skill_source_name "$skill" || return 2
  source_skill=$RIG_VALUE
  RIG_OBSERVATION=unknown
  RIG_OBSERVATION_DETAIL=-
  case "$authority" in
    ki)
      RIG_OBSERVATION=unavailable
      RIG_OBSERVATION_DETAIL='inventory-unavailable'
      return 0
      ;;
    skills-cli)
      rig_skills_cli_load_inventory || return 2
      if [ "$RIG_SKILLS_INVENTORY_STATUS" != ok ]; then
        RIG_OBSERVATION=unavailable
        RIG_OBSERVATION_DETAIL=$RIG_SKILLS_INVENTORY_DETAIL
        return 0
      fi
      found=0
      index=0
      while [ "$index" -lt "${#RIG_SKILLS_INVENTORY_NAMES[@]}" ]; do
        if [ "${RIG_SKILLS_INVENTORY_NAMES[$index]}" = "$source_skill" ]; then
          found=1
          observed_source=${RIG_SKILLS_INVENTORY_SOURCES[$index]}
          agents=${RIG_SKILLS_INVENTORY_AGENTS[$index]}
          break
        fi
        index=$((index + 1))
      done
      if [ "$found" -eq 0 ]; then RIG_OBSERVATION=missing; RIG_OBSERVATION_DETAIL=not-installed; return 0; fi
      if [ -z "$observed_source" ]; then RIG_OBSERVATION=drifted; RIG_OBSERVATION_DETAIL=provenance-missing; return 0; fi
      if [ "$observed_source" != "$source" ]; then RIG_OBSERVATION=drifted; RIG_OBSERVATION_DETAIL='source-mismatch'; return 0; fi
      rig_skills_cli_load_lock
      locked=0
      installed_ref=
      if [ "$RIG_SKILLS_LOCK_STATUS" = ok ]; then
        index=0
        while [ "$index" -lt "${#RIG_SKILLS_LOCK_NAMES[@]}" ]; do
          if [ "${RIG_SKILLS_LOCK_NAMES[$index]}" = "$source_skill" ]; then
            locked=1
            installed_ref=${RIG_SKILLS_LOCK_REFS[$index]}
            break
          fi
          index=$((index + 1))
        done
      fi
      if [ -n "$version" ]; then
        if [ "$RIG_SKILLS_LOCK_STATUS" != ok ]; then
          RIG_OBSERVATION=unavailable
          RIG_OBSERVATION_DETAIL=pin-unverifiable:$RIG_SKILLS_LOCK_STATUS
          return 0
        fi
        if [ "$locked" -eq 0 ]; then
          RIG_OBSERVATION=unavailable
          RIG_OBSERVATION_DETAIL=pin-unverifiable:lock-entry-missing
          return 0
        fi
        if [ "$installed_ref" != "$version" ]; then
          RIG_OBSERVATION=drifted
          RIG_OBSERVATION_DETAIL=version-mismatch:installed=${installed_ref:--}
          return 0
        fi
      elif [ -n "$installed_ref" ]; then
        # `skills update` keeps fetching a recorded ref, so a removed pin persists until reinstalled.
        RIG_OBSERVATION=drifted
        RIG_OBSERVATION_DETAIL=version-mismatch:installed=$installed_ref
        return 0
      fi
      rig_collect_field_values "$section_name" runtime
      for runtime in "${RIG_QUERY_ITEMS[@]}"; do
        rig_skill_runtime_display "$runtime" || return 2
        display=$RIG_VALUE
        case "$agents" in *"\"$display\""*) ;; *) RIG_OBSERVATION=missing; RIG_OBSERVATION_DETAIL=runtime-missing:$runtime; return 0 ;; esac
      done
      RIG_OBSERVATION=present
      if [ -n "$version" ]; then
        RIG_OBSERVATION_DETAIL=verified-pin:$version
      else
        RIG_OBSERVATION_DETAIL=verified-source-and-runtimes
      fi
      return 0
      ;;
    local)
      rig_normalize_artifact_identity "$source"
      root=$RIG_VALUE
      if [ -L "$root" ] || [ ! -d "$root" ] || [ ! -f "$root/SKILL.md" ]; then
        RIG_OBSERVATION=unavailable
        RIG_OBSERVATION_DETAIL=unsafe-local-source
        return 0
      fi
      canonical=$(cd "$root" 2>/dev/null && pwd -P) || { RIG_OBSERVATION=unavailable; RIG_OBSERVATION_DETAIL=unsafe-local-source; return 0; }
      ;;
    runtime|plugin) canonical= ;;
  esac
  rig_collect_field_values "$section_name" runtime
  for runtime in "${RIG_QUERY_ITEMS[@]}"; do
    rig_skill_runtime_path "$runtime" "$source_skill" || return 2
    target=$RIG_VALUE
    if [ ! -e "$target" ] && [ ! -L "$target" ]; then RIG_OBSERVATION=missing; RIG_OBSERVATION_DETAIL=runtime-missing:$runtime; return 0; fi
    if [ "$authority" = local ]; then
      [ -L "$target" ] || { RIG_OBSERVATION=drifted; RIG_OBSERVATION_DETAIL=foreign-target:$runtime; return 0; }
      [ "$(readlink "$target")" = "$canonical" ] || { RIG_OBSERVATION=drifted; RIG_OBSERVATION_DETAIL=source-mismatch:$runtime; return 0; }
    elif [ ! -d "$target" ] || [ ! -f "$target/SKILL.md" ]; then
      RIG_OBSERVATION=drifted
      RIG_OBSERVATION_DETAIL=invalid-projection:$runtime
      return 0
    fi
  done
  RIG_OBSERVATION=present
  RIG_OBSERVATION_DETAIL='authority-owned'
}

rig_observe_skills() {
  local index skill
  RIG_SKILL_STATES=()
  RIG_SKILL_DETAILS=()
  rig_progress_start 'skill observation' "${#RIG_SELECTED_SKILLS[@]}"
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_SKILLS[@]}" ]; do
    skill=${RIG_SELECTED_SKILLS[$index]}
    rig_progress_begin "skill.$skill"
    rig_observe_skill "$skill" || return
    RIG_SKILL_STATES[$index]=$RIG_OBSERVATION
    RIG_SKILL_DETAILS[$index]=$RIG_OBSERVATION_DETAIL
    case "$RIG_OBSERVATION" in
      unknown|unavailable) rig_progress_result failed "skill.$skill" ;;
      *) rig_progress_result succeeded "skill.$skill" ;;
    esac
    index=$((index + 1))
  done
  rig_progress_finish
}

rig_print_skill_status() {
  local index skill authority state detail unhealthy problems

  problems=${1:-0}
  rig_table_reset
  rig_table_add_column SKILL 28 end keep
  rig_table_add_column AUTHORITY 20 end keep
  rig_table_add_column STATE 12
  rig_table_add_column DETAIL 54
  unhealthy=0
  index=0
  while [ "$index" -lt "${#RIG_SELECTED_SKILLS[@]}" ]; do
    skill=${RIG_SELECTED_SKILLS[$index]}
    rig_get_value "skill.$skill" authority || return 2
    authority=$RIG_VALUE
    state=${RIG_SKILL_STATES[$index]}
    detail=${RIG_SKILL_DETAILS[$index]}
    [ "$state" = present ] || unhealthy=$((unhealthy + 1))
    if [ "$problems" -eq 0 ] || [ "$state" != present ]; then
      rig_table_add_row "$skill" "$authority" "$state" "$detail" || return 2
    fi
    index=$((index + 1))
  done
  if [ "$problems" -eq 0 ] || [ "$RIG_TABLE_ROW_COUNT" -gt 0 ]; then
    printf '\n'
    rig_table_print
    printf 'Skill summary: selected=%s unhealthy=%s\n' \
      "${#RIG_SELECTED_SKILLS[@]}" "$unhealthy"
  fi
  RIG_COUNT=$unhealthy
}

rig_skill_source_is_declared() {
  local wanted section_index section_name source_name

  wanted=$1
  section_index=0
  while [ "$section_index" -lt "${#RIG_SECTION_NAMES[@]}" ]; do
    section_name=${RIG_SECTION_NAMES[$section_index]}
    case "$section_name" in
      skill.*)
        if rig_get_value "$section_name" authority && [ "$RIG_VALUE" = skills-cli ]; then
          if rig_get_value "$section_name" source-skill; then
            source_name=$RIG_VALUE
          else
            source_name=${section_name#skill.}
          fi
          if [ "$source_name" = "$wanted" ]; then
            return 0
          fi
        fi
        ;;
    esac
    section_index=$((section_index + 1))
  done
  return 1
}

rig_print_unmanaged_skills() {
  local index name count

  rig_skills_cli_load_inventory || return 2
  if [ "$RIG_SKILLS_INVENTORY_STATUS" != ok ]; then
    printf '\nUnmanaged skills unavailable: %s\n' "$RIG_SKILLS_INVENTORY_DETAIL"
    return 0
  fi
  count=0
  printf '\n'
  rig_table_reset
  rig_table_add_column SKILL 28 end keep
  rig_table_add_column AUTHORITY 20 end keep
  rig_table_add_column STATE 12
  rig_table_add_column DETAIL 54
  index=0
  while [ "$index" -lt "${#RIG_SKILLS_INVENTORY_NAMES[@]}" ]; do
    name=${RIG_SKILLS_INVENTORY_NAMES[$index]}
    if ! rig_skill_source_is_declared "$name"; then
      rig_table_add_row "$name" skills-cli unmanaged global || return 2
      count=$((count + 1))
    fi
    index=$((index + 1))
  done
  rig_table_print
  printf 'Unmanaged skills: %s\n' "$count"
}

rig_status_tool_state() {
  if [ "${RIG_PLAN_RESULTS[$1]}" = neutral ]; then
    RIG_VALUE=catalogue-only
  else
    RIG_VALUE=${RIG_PLAN_STATES[$1]}
  fi
}

rig_status_totals() {
  local index state

  RIG_STATUS_TOOL_UNHEALTHY=0
  RIG_STATUS_SKILL_UNHEALTHY=0
  RIG_STATUS_RESOURCE_UNHEALTHY=0
  RIG_STATUS_PORT_UNHEALTHY=0
  RIG_STATUS_SELECTED=0
  RIG_STATUS_PRESENT=0
  RIG_STATUS_MISSING=0
  RIG_STATUS_DRIFTED=0
  RIG_STATUS_UNAVAILABLE=0
  RIG_STATUS_UNKNOWN=0
  RIG_STATUS_CATALOGUE_ONLY=0
  RIG_STATUS_UNHEALTHY=0
  index=0
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    rig_status_tool_state "$index"
    state=$RIG_VALUE
    case "$state" in
      present) RIG_STATUS_PRESENT=$((RIG_STATUS_PRESENT + 1)) ;;
      missing) RIG_STATUS_MISSING=$((RIG_STATUS_MISSING + 1)) ;;
      drifted) RIG_STATUS_DRIFTED=$((RIG_STATUS_DRIFTED + 1)) ;;
      unavailable) RIG_STATUS_UNAVAILABLE=$((RIG_STATUS_UNAVAILABLE + 1)) ;;
      catalogue-only) RIG_STATUS_CATALOGUE_ONLY=$((RIG_STATUS_CATALOGUE_ONLY + 1)) ;;
      unknown) RIG_STATUS_UNKNOWN=$((RIG_STATUS_UNKNOWN + 1)) ;;
    esac
    rig_status_needs_attention "$index" &&
      RIG_STATUS_TOOL_UNHEALTHY=$((RIG_STATUS_TOOL_UNHEALTHY + 1))
    index=$((index + 1))
  done
  index=0
  while [ "$index" -lt "${#RIG_SKILL_STATES[@]}" ]; do
    [ "${RIG_SKILL_STATES[$index]}" = present ] ||
      RIG_STATUS_SKILL_UNHEALTHY=$((RIG_STATUS_SKILL_UNHEALTHY + 1))
    index=$((index + 1))
  done
  index=0
  while [ "$index" -lt "${#RIG_RESOURCE_PLAN_STATES[@]}" ]; do
    [ "${RIG_RESOURCE_PLAN_STATES[$index]}" = present ] ||
      RIG_STATUS_RESOURCE_UNHEALTHY=$((RIG_STATUS_RESOURCE_UNHEALTHY + 1))
    index=$((index + 1))
  done
  RIG_STATUS_RESOURCE_UNHEALTHY=$((RIG_STATUS_RESOURCE_UNHEALTHY \
    + ${#RIG_STALE_RESOURCE_IDS[@]}))
  index=0
  while [ "$index" -lt "${#RIG_PORT_STATES[@]}" ]; do
    [ "${RIG_PORT_STATES[$index]}" = present ] ||
      RIG_STATUS_PORT_UNHEALTHY=$((RIG_STATUS_PORT_UNHEALTHY + 1))
    index=$((index + 1))
  done
  RIG_STATUS_UNHEALTHY=$((RIG_STATUS_TOOL_UNHEALTHY + RIG_STATUS_SKILL_UNHEALTHY \
    + RIG_STATUS_RESOURCE_UNHEALTHY + RIG_STATUS_PORT_UNHEALTHY))
  RIG_STATUS_SELECTED=$((${#RIG_PLAN_TOOLS[@]} + ${#RIG_SKILL_STATES[@]} \
    + ${#RIG_RESOURCE_PLAN_STATES[@]} + ${#RIG_STALE_RESOURCE_IDS[@]} \
    + ${#RIG_PORT_STATES[@]}))
}

# A catalogue-only tool is observed by artefact and materialises through no
# provider, so a state other than present is the truth about it rather than
# work for a person. The apply result records that neutrality.
rig_status_needs_attention() {
  local index

  index=$1
  [ "${RIG_PLAN_RESULTS[$index]}" != neutral ] || return 1
  [ "${RIG_PLAN_STATES[$index]}" != present ] || return 1
}

# The verdict a reader wants before any table: how much of the selection needs
# them, and where. Sections with nothing outstanding are not named.
rig_print_status_verdict() {
  local breakdown noun

  breakdown=
  noun=entries
  [ "$RIG_STATUS_SELECTED" -ne 1 ] || noun=entry
  if [ "$RIG_STATUS_UNHEALTHY" -gt 0 ]; then
    [ "$RIG_STATUS_TOOL_UNHEALTHY" -eq 0 ] ||
      breakdown="tools $RIG_STATUS_TOOL_UNHEALTHY"
    if [ "$RIG_STATUS_SKILL_UNHEALTHY" -gt 0 ]; then
      [ -z "$breakdown" ] || breakdown="$breakdown, "
      breakdown="${breakdown}skills $RIG_STATUS_SKILL_UNHEALTHY"
    fi
    if [ "$RIG_STATUS_RESOURCE_UNHEALTHY" -gt 0 ]; then
      [ -z "$breakdown" ] || breakdown="$breakdown, "
      breakdown="${breakdown}resources $RIG_STATUS_RESOURCE_UNHEALTHY"
    fi
    if [ "$RIG_STATUS_PORT_UNHEALTHY" -gt 0 ]; then
      [ -z "$breakdown" ] || breakdown="$breakdown, "
      breakdown="${breakdown}ports $RIG_STATUS_PORT_UNHEALTHY"
    fi
  fi
  if [ -n "$breakdown" ]; then
    printf 'Needs attention: %s of %s %s (%s)\n' \
      "$RIG_STATUS_UNHEALTHY" "$RIG_STATUS_SELECTED" "$noun" "$breakdown"
  else
    printf 'Needs attention: %s of %s %s\n' \
      "$RIG_STATUS_UNHEALTHY" "$RIG_STATUS_SELECTED" "$noun"
  fi
}

rig_json_envelope() {
  rig_json_escape "$RIG_VERSION"
  printf '{"schema":1,"rig":"%s","command":"%s"' "$RIG_VALUE" "$1"
  rig_json_field ',' profile "$RIG_RESOLVED_PROFILE"
  rig_json_field ',' platform "$RIG_RESOLVED_PLATFORM"
  RIG_VALUE=$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null) || RIG_VALUE=
  if [ -n "$RIG_VALUE" ]; then
    printf ',"observed_at":"%s"' "$RIG_VALUE"
  else
    printf ',"observed_at":null'
  fi
}

rig_status_json() {
  local unmanaged_requested retired_requested index separator healthy port section_name number mode owner state

  unmanaged_requested=$1
  retired_requested=${2:-0}
  rig_json_envelope status
  if [ "$RIG_STATUS_UNHEALTHY" -eq 0 ] && rig_history_healthy; then healthy=true; else healthy=false; fi
  printf ',"healthy":%s' "$healthy"
  printf ',"summary":{"present":%s,"missing":%s,"drifted":%s,"unavailable":%s,"unknown":%s,"catalogue_only":%s,"unhealthy":%s}' \
    "$RIG_STATUS_PRESENT" "$RIG_STATUS_MISSING" "$RIG_STATUS_DRIFTED" \
    "$RIG_STATUS_UNAVAILABLE" "$RIG_STATUS_UNKNOWN" "$RIG_STATUS_CATALOGUE_ONLY" \
    "$RIG_STATUS_UNHEALTHY"
  printf ',"historical_failure_count":%s' "${#RIG_APPLY_FAILURE_KEYS[@]}"

  printf ',"tools":['
  index=0
  separator=
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    rig_status_tool_state "$index"
    state=$RIG_VALUE
    rig_json_field "$separator{" id "${RIG_PLAN_TOOLS[$index]}"
    rig_json_field ',' provider "${RIG_PLAN_PROVIDERS[$index]}"
    rig_json_field ',' state "$state"
    rig_json_field ',' detail "${RIG_PLAN_DETAILS[$index]}"
    printf '}'
    separator=,
    index=$((index + 1))
  done
  printf ']'

  printf ',"skills":['
  index=0
  separator=
  while [ "$index" -lt "${#RIG_SKILL_STATES[@]}" ]; do
    rig_get_value "skill.${RIG_SELECTED_SKILLS[$index]}" authority || return 2
    rig_json_field "$separator{" id "${RIG_SELECTED_SKILLS[$index]}"
    rig_json_field ',' authority "$RIG_VALUE"
    rig_json_field ',' state "${RIG_SKILL_STATES[$index]}"
    rig_json_field ',' detail "${RIG_SKILL_DETAILS[$index]}"
    printf '}'
    separator=,
    index=$((index + 1))
  done
  printf ']'

  printf ',"resources":['
  index=0
  separator=
  while [ "$index" -lt "${#RIG_RESOURCE_PLAN_STATES[@]}" ]; do
    section_name=${RIG_RESOURCE_PLAN_SECTIONS[$index]}
    rig_section_index "$section_name" || return 2
    rig_get_value "$section_name" provider || return 2
    owner=$RIG_VALUE
    rig_json_field "$separator{" id "${RIG_SECTION_IDS[$RIG_INDEX]}"
    rig_json_field ',' kind "${RIG_SECTION_TYPES[$RIG_INDEX]}"
    rig_json_field ',' provider "$owner"
    rig_json_field ',' state "${RIG_RESOURCE_PLAN_STATES[$index]}"
    rig_json_field ',' detail "${RIG_RESOURCE_PLAN_DETAILS[$index]}"
    printf '}'
    separator=,
    index=$((index + 1))
  done
  index=0
  while [ "$index" -lt "${#RIG_STALE_RESOURCE_IDS[@]}" ]; do
    rig_json_field "$separator{" id "${RIG_STALE_RESOURCE_IDS[$index]}"
    rig_json_field ',' kind "${RIG_STALE_RESOURCE_KINDS[$index]}"
    rig_json_field ',' provider "${RIG_STALE_RESOURCE_PROVIDERS[$index]}"
    rig_json_field ',' state drifted
    rig_json_field ',' detail "retire-pending:${RIG_STALE_RESOURCE_LOCATORS[$index]}"
    printf '}'
    separator=,
    index=$((index + 1))
  done
  printf ']'

  printf ',"ports":['
  index=0
  separator=
  while [ "$index" -lt "${#RIG_PORT_STATES[@]}" ]; do
    port=${RIG_SELECTED_PORTS[$index]}
    section_name=port.$port
    rig_get_value "$section_name" port || return 2
    number=$RIG_VALUE
    rig_get_value "$section_name" mode || return 2
    mode=$RIG_VALUE
    rig_get_value "$section_name" owner || return 2
    owner=$RIG_VALUE
    rig_json_field "$separator{" id "$port"
    printf ',"number":%s' "$number"
    rig_json_field ',' protocol tcp
    rig_json_field ',' mode "$mode"
    rig_json_field ',' owner "$owner"
    rig_json_field ',' state "${RIG_PORT_STATES[$index]}"
    rig_json_field ',' detail "${RIG_PORT_DETAILS[$index]}"
    printf '}'
    separator=,
    index=$((index + 1))
  done
  printf ']'

  if [ "$unmanaged_requested" -eq 1 ]; then
    printf ',"unmanaged":['
    index=0
    separator=
    while [ "$index" -lt "${#RIG_UNMANAGED_IDENTITIES[@]}" ]; do
      rig_json_field "$separator{" id "${RIG_UNMANAGED_IDENTITIES[$index]}"
      rig_json_field ',' provider "${RIG_UNMANAGED_PROVIDERS[$index]}"
      rig_json_field ',' state unmanaged
      rig_json_field ',' detail "${RIG_UNMANAGED_DETAILS[$index]}"
      printf '}'
      separator=,
      index=$((index + 1))
    done
    printf '],"unmanaged_problems":['
    index=0
    separator=
    while [ "$index" -lt "${#RIG_UNMANAGED_PROBLEMS[@]}" ]; do
      rig_json_escape "${RIG_UNMANAGED_PROBLEMS[$index]}"
      printf '%s"%s"' "$separator" "$RIG_VALUE"
      separator=,
      index=$((index + 1))
    done
    printf ']'
  else
    printf ',"unmanaged":null,"unmanaged_problems":null'
  fi
  if [ "$retired_requested" -eq 1 ]; then
    rig_retired_json
  fi
  rig_history_json
  printf '}\n'
  [ "$RIG_STATUS_UNHEALTHY" -eq 0 ] && rig_history_healthy
}

rig_command_status() {
  local profile index tool provider state detail unmanaged_requested format
  local problems retired_requested format_seen profile_seen

  profile=
  profile_seen=0
  unmanaged_requested=0
  retired_requested=0
  format=text
  format_seen=0
  problems=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help)
        rig_command_help status
        return
        ;;
      --unmanaged)
        if [ "$unmanaged_requested" -eq 1 ]; then
          rig_command_syntax_error status
          return
        fi
        unmanaged_requested=1
        shift
        ;;
      --retired)
        if [ "$retired_requested" -eq 1 ]; then
          rig_command_syntax_error status
          return
        fi
        retired_requested=1
        shift
        ;;
      --problems)
        if [ "$problems" -eq 1 ]; then
          rig_command_syntax_error status
          return
        fi
        problems=1
        shift
        ;;
      --profile)
        if [ "$profile_seen" -eq 1 ] || [ "$#" -lt 2 ] || [ -z "$2" ]; then
          rig_command_syntax_error status
          return
        fi
        profile=$2
        profile_seen=1
        shift 2
        ;;
      --format)
        case "$format_seen:${2:-}" in
          0:text|0:json) format=$2 ;;
          *)
            rig_command_syntax_error status
            return
            ;;
        esac
        format_seen=1
        shift 2
        ;;
      *)
        rig_command_syntax_error status
        return
        ;;
    esac
  done

  rig_resolve_operational_plan "$profile" || return
  rig_observe_plan || return
  if [ "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" -gt 0 ] ||
    [ "${#RIG_STALE_RESOURCE_IDS[@]}" -gt 0 ]; then
    rig_observe_resource_plan || return
  fi
  if [ "${#RIG_SELECTED_PORTS[@]}" -gt 0 ]; then
    rig_observe_ports || return
  fi
  if [ "${#RIG_SELECTED_SKILLS[@]}" -gt 0 ]; then
    rig_observe_skills || return
  fi
  if [ "$unmanaged_requested" -eq 1 ]; then
    rig_collect_unmanaged || return
  fi
  if [ "$retired_requested" -eq 1 ]; then
    rig_collect_retired_applications || return
  fi
  rig_status_totals
  rig_history_project || return
  if [ "$RIG_STATUS_UNHEALTHY" -eq 0 ] && rig_history_healthy; then
    rig_outcome_note healthy "present=$RIG_STATUS_PRESENT"
  else
    rig_outcome_note unhealthy "unhealthy=$RIG_STATUS_UNHEALTHY present=$RIG_STATUS_PRESENT historical=${#RIG_APPLY_FAILURE_KEYS[@]} history-unavailable=${RIG_APPLY_HISTORY_UNAVAILABLE:-no}"
  fi
  if [ "$format" = json ]; then
    rig_status_json "$unmanaged_requested" "$retired_requested"
    return
  fi
  rig_print_status_verdict
  if ! rig_history_healthy; then
    printf 'Historical attention: failures=%s history-unavailable=%s (separate from current observations)\n' \
      "${#RIG_APPLY_FAILURE_KEYS[@]}" "${RIG_APPLY_HISTORY_UNAVAILABLE:-no}"
  fi
  printf 'Profile: %s\nPlatform: %s\n' "$RIG_RESOLVED_PROFILE" "$RIG_RESOLVED_PLATFORM"
  rig_table_reset
  rig_table_add_column TOOL 28 end keep
  rig_table_add_column PROVIDER 18 end keep
  rig_table_add_column STATE 14
  rig_table_add_column DETAIL 56
  index=0
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    tool=${RIG_PLAN_TOOLS[$index]}
    provider=${RIG_PLAN_PROVIDERS[$index]}
    rig_status_tool_state "$index"
    state=$RIG_VALUE
    detail=${RIG_PLAN_DETAILS[$index]}
    if [ "$problems" -eq 0 ] || rig_status_needs_attention "$index"; then
      rig_table_add_row "$tool" "$provider" "$state" "$detail" || return 2
    fi
    index=$((index + 1))
  done
  if [ "$problems" -eq 0 ] || [ "$RIG_TABLE_ROW_COUNT" -gt 0 ]; then
    rig_table_print
    printf 'Summary: present=%s missing=%s drifted=%s unavailable=%s unknown=%s catalogue-only=%s\n' \
      "$RIG_STATUS_PRESENT" "$RIG_STATUS_MISSING" "$RIG_STATUS_DRIFTED" \
      "$RIG_STATUS_UNAVAILABLE" "$RIG_STATUS_UNKNOWN" "$RIG_STATUS_CATALOGUE_ONLY"
  fi
  if [ "${#RIG_SELECTED_SKILLS[@]}" -gt 0 ]; then
    rig_print_skill_status "$problems" || return
  fi
  if [ "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" -gt 0 ] ||
    [ "${#RIG_STALE_RESOURCE_IDS[@]}" -gt 0 ]; then
    rig_print_resource_status "$problems" || return
  fi
  if [ "${#RIG_SELECTED_PORTS[@]}" -gt 0 ]; then
    rig_print_port_status "$problems" || return
  fi
  if [ "$unmanaged_requested" -eq 1 ]; then
    printf '\n'
    rig_table_reset
    rig_table_add_column IDENTITY 32 end keep
    rig_table_add_column PROVIDER 18 end keep
    rig_table_add_column STATE 12
    rig_table_add_column DETAIL 52
    index=0
    while [ "$index" -lt "${#RIG_UNMANAGED_IDENTITIES[@]}" ]; do
      rig_table_add_row \
        "${RIG_UNMANAGED_IDENTITIES[$index]}" \
        "${RIG_UNMANAGED_PROVIDERS[$index]}" \
        unmanaged \
        "${RIG_UNMANAGED_DETAILS[$index]}" || return 2
      index=$((index + 1))
    done
    rig_table_print
    index=0
    while [ "$index" -lt "${#RIG_UNMANAGED_PROBLEMS[@]}" ]; do
      printf '%s\n' "${RIG_UNMANAGED_PROBLEMS[$index]}"
      index=$((index + 1))
    done
    printf 'Unmanaged: %s\n' "${#RIG_UNMANAGED_IDENTITIES[@]}"
    rig_print_unmanaged_listeners || return
    rig_print_unmanaged_skills || return
  fi
  if [ "$retired_requested" -eq 1 ]; then
    rig_retired_print || return
  fi
  rig_history_print || return
  [ "$RIG_STATUS_UNHEALTHY" -eq 0 ] && rig_history_healthy
}

rig_doctor_path_finding() {
  local label candidate ancestor

  label=$1
  candidate=$2
  if [ -e "$candidate" ]; then
    if [ ! -d "$candidate" ]; then
      printf '  %s: %s; owner=configuration; action=replace-with-directory\n' "$label" "$candidate"
      return 0
    fi
    if [ ! -r "$candidate" ] || [ ! -x "$candidate" ]; then
      printf '  %s: %s; owner=configuration; action=restore-directory-access\n' "$label" "$candidate"
      return 0
    fi
    return 1
  fi

  ancestor=$candidate
  while [ ! -e "$ancestor" ] && [ "$ancestor" != / ]; do
    ancestor=${ancestor%/*}
    [ -n "$ancestor" ] || ancestor=/
  done
  if [ ! -d "$ancestor" ] || [ ! -w "$ancestor" ] || [ ! -x "$ancestor" ]; then
    printf '  %s: %s; owner=configuration; action=make-parent-writable\n' "$label" "$candidate"
    return 0
  fi
  return 1
}

rig_doctor_competing_autoupdate() {
  local platform declared

  platform=$1
  RIG_VALUE=
  [ "$platform" = macos ] || return 0
  [ -n "${HOME:-}" ] || return 0
  [ -f "$HOME/Library/LaunchAgents/com.github.domt4.homebrew-autoupdate.plist" ] || return 0
  declared=0
  ! rig_get_value provider.homebrew autoupdate-interval || declared=1
  # A declared interval is Rig's own agent; an undeclared one advances Homebrew
  # alone on a private timer, which is the person's call to keep or retire.
  [ "$declared" -eq 0 ] || { RIG_VALUE=; return 0; }
  RIG_VALUE='  homebrew: autoupdate-agent; owner=homebrew; action=none'
}

rig_doctor_incompatible_tools() {
  local profile platform index tool count information
  local -a tools

  profile=$1
  platform=$2
  count=0
  information=
  rig_collect_section_ids tool
  tools=("${RIG_QUERY_ITEMS[@]+"${RIG_QUERY_ITEMS[@]}"}")
  index=0
  while [ "$index" -lt "${#tools[@]}" ]; do
    tool=${tools[$index]}
    if { rig_profile_contains_declared_tool "$profile" "$tool" ||
      rig_profile_requires_tool "$profile" "$tool"; } &&
      ! rig_tool_supports_platform "$tool" "$platform"; then
      information="${information}  ${tool}: incompatible-platform; owner=catalogue; action=none"$'\n'
      count=$((count + 1))
    fi
    index=$((index + 1))
  done
  RIG_COUNT=$count
  RIG_VALUE=${information%$'\n'}
}

rig_observe_manager_tool() {
  local tool binding manager executable
  tool=$1
  binding=$2
  rig_get_value "tool.$tool" provides || return 1
  manager=$RIG_VALUE
  rig_provider_executable "$manager" "$manager" manager || return 2
  executable=$RIG_VALUE
  if ! rig_executable_available "$executable"; then
    RIG_OBSERVATION=unavailable
    RIG_OBSERVATION_DETAIL='manager-missing'
    return 0
  fi
  if [ "$manager" = homebrew ] || [ -z "$binding" ]; then
    RIG_OBSERVATION=present
    RIG_OBSERVATION_DETAIL='manager-available'
    return 0
  fi
  return 1
}

rig_doctor_managers() {
  local index tool binding provider adapter manager owner executable state action seen
  RIG_DOCTOR_MANAGERS=
  RIG_DOCTOR_MANAGER_WARNINGS=
  RIG_DOCTOR_MANAGER_WARNING_COUNT=0
  seen=$'\n'
  index=0
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    tool=${RIG_PLAN_TOOLS[$index]}
    binding=${RIG_PLAN_BINDINGS[$index]}
    provider=${RIG_PLAN_PROVIDERS[$index]}
    index=$((index + 1))
    [ -n "$binding" ] || continue
    rig_provider_adapter "$provider" || return 2
    adapter=$RIG_VALUE
    if [ "$adapter" = custom ]; then
      manager=provider:$provider
      rig_custom_provider_executable "$provider" || return 2
      executable=$RIG_VALUE
    elif rig_manager_is_builtin "$adapter"; then
      manager=$adapter
      rig_get_value "$binding" kind || return 2
      rig_provider_executable "$provider" "$adapter" "$RIG_VALUE" || return 2
      executable=$RIG_VALUE
    else
      continue
    fi
    case "$seen" in *$'\n'"$manager"$'\n'*) continue ;; esac
    seen=$seen$manager$'\n'
    owner=provider:$provider
    if [ "$adapter" != custom ] && rig_selected_manager_tool "$adapter"; then
      owner=$RIG_VALUE
    elif [ "$adapter" != custom ] && [ "${#RIG_MANAGER_NAMES[@]}" -gt 0 ]; then
      RIG_DOCTOR_MANAGER_WARNINGS="${RIG_DOCTOR_MANAGER_WARNINGS}  manager-not-declared:$manager; owner=configuration; action=declare-manager-tool"$'\n'
      RIG_DOCTOR_MANAGER_WARNING_COUNT=$((RIG_DOCTOR_MANAGER_WARNING_COUNT + 1))
    fi
    state=available
    action=none
    if ! rig_executable_available "$executable"; then
      state=unavailable
      case "$adapter:$owner" in
        homebrew:*) action=install-homebrew ;;
        custom:*|*:provider:*) action=install-or-configure-provider ;;
        *) action=run-rig-apply ;;
      esac
    fi
    RIG_DOCTOR_MANAGERS="${RIG_DOCTOR_MANAGERS}  $manager: $state; owner=$owner; action=$action"$'\n'
  done
  RIG_DOCTOR_MANAGERS=${RIG_DOCTOR_MANAGERS%$'\n'}
  RIG_DOCTOR_MANAGER_WARNINGS=${RIG_DOCTOR_MANAGER_WARNINGS%$'\n'}
}

rig_observe_plan() {
  local index tool binding provider adapter state detail findings present catalogue_only
  local findings_output progress_label

  findings=0
  present=0
  catalogue_only=0
  findings_output=
  RIG_PLAN_RESULTS=()
  RIG_PLAN_DETAILS=()
  RIG_PLAN_STATES=()
  rig_progress_start 'tool observation' "${#RIG_PLAN_TOOLS[@]}"
  index=0
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    tool=${RIG_PLAN_TOOLS[$index]}
    binding=${RIG_PLAN_BINDINGS[$index]}
    provider=${RIG_PLAN_PROVIDERS[$index]}
    # A catalogue-only tool records its provider as the empty marker, and a
    # qualified identity that names no provider is worse than a bare one.
    progress_label=$tool
    case "$provider" in
    ''|-) ;;
    *) progress_label="$provider:$tool" ;;
    esac
    rig_progress_begin "$progress_label"
    detail=-
    if rig_observe_manager_tool "$tool" "$binding"; then
      state=$RIG_OBSERVATION
      detail=$RIG_OBSERVATION_DETAIL
      if [ "$state" = present ]; then
        RIG_PLAN_RESULTS[$index]=observed
      else
        RIG_PLAN_RESULTS[$index]=failed
      fi
    elif [ -z "$binding" ]; then
      state=unavailable
      detail=catalogue-only
      RIG_PLAN_RESULTS[$index]=neutral
      catalogue_only=$((catalogue_only + 1))
    elif rig_plan_blocker "$tool"; then
      state=unknown
      detail=blocked-by:$RIG_VALUE
      RIG_PLAN_RESULTS[$index]=skipped
    elif ! rig_provider_has_capability "$provider" observe; then
      state=unavailable
      detail=unsupported-capability:observe
      RIG_PLAN_RESULTS[$index]=failed
    else
      rig_provider_adapter "$provider" || return 2
      adapter=$RIG_VALUE
      if [ "$adapter" != custom ] && ! rig_adapter_is_builtin "$adapter"; then
        state=unavailable
        detail=unsupported-adapter:$adapter
        RIG_PLAN_RESULTS[$index]=failed
      else
      rig_observe_provider "$tool" "$binding" "$provider" || return
      rig_observe_application "$tool" "$binding" "$provider" || return
      state=$RIG_OBSERVATION
      detail=$RIG_OBSERVATION_DETAIL
      if [ "$state" = present ]; then
        rig_observe_tool_artifacts "$tool" || return
        state=$RIG_ARTIFACT_STATE
        [ "$RIG_ARTIFACT_DETAIL" = - ] || detail=$RIG_ARTIFACT_DETAIL
      fi
      if [ "$state" = present ]; then
        rig_observe_tool_clis "$tool" || return
        state=$RIG_CLI_STATE
        [ "$RIG_CLI_DETAIL" = - ] || detail=$RIG_CLI_DETAIL
      fi
      if [ "$state" = present ] || [ "$state" = missing ] || [ "$state" = drifted ]; then
          RIG_PLAN_RESULTS[$index]=observed
        else
          RIG_PLAN_RESULTS[$index]=failed
        fi
      fi
    fi
    RIG_PLAN_DETAILS[$index]=$detail
    RIG_PLAN_STATES[$index]=$state
    if [ "${RIG_PLAN_RESULTS[$index]}" = neutral ]; then
      :
    elif [ "$state" = present ]; then
      present=$((present + 1))
    else
      case "$state:$detail" in
        missing:*) RIG_OBSERVATION_DETAIL=run-rig-apply ;;
        drifted:source-mismatch:*) RIG_OBSERVATION_DETAIL=manual-source-review ;;
        drifted:interpreter-missing) RIG_OBSERVATION_DETAIL=reinstall-with-rig-apply ;;
        drifted:*) RIG_OBSERVATION_DETAIL=review-then-run-rig-apply ;;
        unknown:blocked-by:*) RIG_OBSERVATION_DETAIL=resolve-${detail#blocked-by:} ;;
        unavailable:unsupported-capability:*) RIG_OBSERVATION_DETAIL=declare-observe-capability ;;
        unavailable:unsupported-adapter:*) RIG_OBSERVATION_DETAIL=select-supported-adapter ;;
        unavailable:manager-missing)
          rig_get_value "tool.$tool" provides || return 2
          if [ "$RIG_VALUE" = homebrew ]; then
            RIG_OBSERVATION_DETAIL=install-homebrew
          else
            RIG_OBSERVATION_DETAIL=run-rig-apply
          fi
          ;;
        unavailable:executable-unavailable) RIG_OBSERVATION_DETAIL=install-or-configure-provider ;;
        *) RIG_OBSERVATION_DETAIL=inspect-provider-diagnostics ;;
      esac
      findings_output="${findings_output}  ${tool}: ${state} via ${provider} (${detail}); owner=${provider}; action=${RIG_OBSERVATION_DETAIL}"$'\n'
      findings=$((findings + 1))
    fi
    case "${RIG_PLAN_RESULTS[$index]}" in
      neutral|skipped) rig_progress_result skipped "$progress_label" ;;
      observed) rig_progress_result succeeded "$progress_label" ;;
      *) rig_progress_result failed "$progress_label" ;;
    esac
    index=$((index + 1))
  done
  rig_progress_finish
  RIG_APPLICATION_INFORMATION=
  index=0
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    case "${RIG_PLAN_STATES[$index]}:${RIG_PLAN_DETAILS[$index]}" in
      present:self-updating*)
        RIG_APPLICATION_INFORMATION="${RIG_APPLICATION_INFORMATION}  ${RIG_PLAN_TOOLS[$index]}: ${RIG_PLAN_DETAILS[$index]}; action=none"$'\n' ;;
    esac
    index=$((index + 1))
  done
  RIG_APPLICATION_INFORMATION=${RIG_APPLICATION_INFORMATION%$'\n'}
  RIG_VALUE=${findings_output%$'\n'}
  RIG_DOCTOR_FINDINGS=$findings
  RIG_DOCTOR_PRESENT=$present
  RIG_DOCTOR_CATALOGUE_ONLY=$catalogue_only
}

rig_json_lines() {
  local blob line separator

  blob=$1
  printf '['
  separator=
  if [ -n "$blob" ]; then
    while IFS= read -r line; do
      line=${line#"${line%%[![:space:]]*}"}
      [ -n "$line" ] || continue
      rig_json_escape "$line"
      printf '%s"%s"' "$separator" "$RIG_VALUE"
      separator=,
    done <<< "$blob"
  fi
  printf ']'
}

# A selected launchd resource can start only when its program and working directory exist.
# Returns 0 with RIG_VALUE naming the first blocker; a bare program name is left to launchd.
rig_resource_launch_blocker() {
  local section_name section_index field_index field_end value

  section_name=$1
  rig_section_index "$section_name" || return 1
  section_index=$RIG_INDEX
  field_index=${RIG_SECTION_FIELD_STARTS[$section_index]}
  field_end=${RIG_SECTION_FIELD_ENDS[$section_index]}
  while [ "$field_index" -lt "$field_end" ]; do
    if [ "${RIG_FIELD_KEYS[$field_index]}" = program ]; then
      rig_launchd_expand_home "${RIG_FIELD_VALUES[$field_index]}" || return 1
      value=$RIG_VALUE
      case "$value" in
        */*)
          if [ ! -e "$value" ]; then
            RIG_VALUE=program-missing:$value
            return 0
          elif [ -d "$value" ] || [ ! -x "$value" ]; then
            RIG_VALUE=program-not-executable:$value
            return 0
          fi
          ;;
      esac
      break
    fi
    field_index=$((field_index + 1))
  done
  if rig_get_value "$section_name" working-directory; then
    rig_launchd_expand_home "$RIG_VALUE" || return 1
    value=$RIG_VALUE
    if [ ! -d "$value" ]; then
      RIG_VALUE=working-directory-missing:$value
      return 0
    fi
  fi
  return 1
}

rig_stat_command() {
  rig_native_command stat "${RIG_STAT_COMMAND:-}"
}

# Epoch seconds at which the installed form of TOOL last changed, in RIG_VALUE.
# Only an installed Homebrew formula is observable: its newest keg directory is
# created by every install, upgrade and reinstall. Any other kind, or an
# unreadable keg, is unobservable and fails, so a caller never guesses.
rig_tool_changed_epoch() {
  local tool index binding provider adapter kind locator executable cellar keg stat_command mtime newest

  tool=$1
  index=0
  binding=
  while [ "$index" -lt "${#RIG_PLAN_TOOLS[@]}" ]; do
    if [ "${RIG_PLAN_TOOLS[$index]}" = "$tool" ]; then
      binding=${RIG_PLAN_BINDINGS[$index]}
      provider=${RIG_PLAN_PROVIDERS[$index]}
      break
    fi
    index=$((index + 1))
  done
  [ -n "$binding" ] || return 1
  rig_provider_adapter "$provider" || return 1
  adapter=$RIG_VALUE
  [ "$adapter" = homebrew ] || return 1
  rig_get_value "$binding" kind || return 1
  kind=$RIG_VALUE
  [ "$kind" = formula ] || return 1
  rig_get_value "$binding" locator || return 1
  locator=${RIG_VALUE##*/}
  rig_lifecycle_executable "$provider" "$binding" || return 1
  executable=$RIG_VALUE
  rig_executable_available "$executable" || return 1
  cellar=$("$executable" --cellar "$locator" </dev/null 2>/dev/null) || return 1
  [ -n "$cellar" ] && [ -d "$cellar" ] || return 1
  rig_stat_command || return 1
  stat_command=$RIG_VALUE
  newest=
  for keg in "$cellar"/*; do
    [ -d "$keg" ] || continue
    mtime=$("$stat_command" -f %m "$keg" 2>/dev/null)
    case "$mtime" in ''|*[!0-9]*) mtime=$("$stat_command" -c %Y "$keg" 2>/dev/null) ;; esac
    case "$mtime" in ''|*[!0-9]*) continue ;; esac
    if [ -z "$newest" ] || [ "$mtime" -gt "$newest" ]; then newest=$mtime; fi
  done
  [ -n "$newest" ] || return 1
  RIG_VALUE=$newest
}

# Seconds a process has run, in RIG_VALUE, from ps etime ([[dd-]hh:]mm:ss).
rig_process_age_seconds() {
  local pid command etime days rest hours minutes seconds total

  pid=$1
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  rig_ps_command || return 1
  command=$RIG_VALUE
  etime=$("$command" -o etime= -p "$pid" 2>/dev/null) || return 1
  etime=${etime//[[:space:]]/}
  days=0
  case "$etime" in *-*) days=${etime%%-*}; etime=${etime#*-} ;; esac
  hours=0
  case "$etime" in
    *:*:*) hours=${etime%%:*}; rest=${etime#*:}; minutes=${rest%%:*}; seconds=${rest#*:} ;;
    *:*) minutes=${etime%%:*}; seconds=${etime#*:} ;;
    *) return 1 ;;
  esac
  case "$days$hours$minutes$seconds" in ''|*[!0-9]*) return 1 ;; esac
  total=$((10#$days * 24 + 10#$hours))
  total=$((total * 60 + 10#$minutes))
  RIG_VALUE=$((total * 60 + 10#$seconds))
}

# A selected service that declares a subject tool, wants to run, is a launchd
# job and is running now: sets RIG_SERVICE_TOOL and RIG_SERVICE_PID. Read-only.
rig_service_restartable() {
  local section_name provider label

  section_name=$1
  RIG_SERVICE_TOOL=
  RIG_SERVICE_PID=
  case "$section_name" in service.*) ;; *) return 1 ;; esac
  rig_get_value "$section_name" subject || return 1
  RIG_SERVICE_TOOL=$RIG_VALUE
  rig_get_value "$section_name" desired-state || return 1
  [ "$RIG_VALUE" = running ] || return 1
  rig_get_value "$section_name" provider || return 1
  provider=$RIG_VALUE
  rig_provider_adapter "$provider" || return 1
  [ "$RIG_VALUE" = launchd ] || return 1
  rig_get_value "$section_name" locator || return 1
  label=$RIG_VALUE
  rig_launchd_load_state "$label" || return 1
  [ "$RIG_LAUNCHD_LOAD_STATE" = loaded ] && [ -n "$RIG_LAUNCHD_PID" ] || return 1
  RIG_SERVICE_PID=$RIG_LAUNCHD_PID
}

# A running service with a subject tool is stale when its process started before
# that tool's installed form last changed (RIG-ORCH-048). Succeeds only for a
# stale service and then sets RIG_SERVICE_STALE_TOOL; it fails, quietly, for
# anything it cannot show to be stale. Read-only.
rig_service_stale() {
  local age changed now tool

  RIG_SERVICE_STALE_TOOL=
  rig_service_restartable "$1" || return 1
  tool=$RIG_SERVICE_TOOL
  rig_process_age_seconds "$RIG_SERVICE_PID" || return 1
  age=$RIG_VALUE
  rig_tool_changed_epoch "$tool" || return 1
  changed=$RIG_VALUE
  now=$(date +%s) || return 1
  # ps and the keg directory both round to whole seconds; two seconds of slack
  # keeps a restart made right after an upgrade from reading as stale.
  [ "$age" -gt $((now - changed + 2)) ] || return 1
  RIG_SERVICE_STALE_TOOL=$tool
}

# Homebrew builds with the Command Line Tools, so their absence, or a major version behind
# macOS, fails every Homebrew item for one shared reason. Xcode.app selections are left alone.
rig_doctor_command_line_tools() {
  local provider uses_homebrew path report line installed system

  RIG_VALUE=
  RIG_DOCTOR_CLT_CHECKED=0
  [ "$RIG_RESOLVED_PLATFORM" = macos ] || return 0
  uses_homebrew=0
  for provider in "${RIG_PLAN_PROVIDERS[@]+"${RIG_PLAN_PROVIDERS[@]}"}"; do
    [ "$provider" != homebrew ] || uses_homebrew=1
  done
  [ "$uses_homebrew" -eq 1 ] || return 0
  RIG_DOCTOR_CLT_CHECKED=1
  if ! path=$("${RIG_XCODE_SELECT:-/usr/bin/xcode-select}" -p 2>/dev/null) || [ -z "$path" ]; then
    RIG_VALUE='  command-line-tools: missing (homebrew-items-fail-until-installed); owner=environment; action=run-xcode-select-install'
    return 0
  fi
  case "$path" in */CommandLineTools|*/CommandLineTools/*) ;; *) return 0 ;; esac
  report=$("${RIG_PKGUTIL:-/usr/sbin/pkgutil}" --pkg-info=com.apple.pkg.CLTools_Executables 2>/dev/null) || report=
  installed=
  while IFS= read -r line; do
    case "$line" in version:\ *) installed=${line#version: } ;; esac
  done <<< "$report"
  system=$("${RIG_SW_VERS:-/usr/bin/sw_vers}" -productVersion 2>/dev/null) || system=
  case "${installed%%.*}:${system%%.*}" in
    *[!0-9:]*|:*|*:) return 0 ;;
  esac
  [ "${installed%%.*}" -lt "${system%%.*}" ] || return 0
  RIG_VALUE="  command-line-tools: outdated (installed:$installed;macos:$system;homebrew-items-fail-until-updated); owner=environment; action=update-command-line-tools"
}

# A held lock refuses every later live run on its platform. Read each lock
# without creating, changing or removing it: an active owner only warns, while a
# stale, unknown or unsafe lock fails. Recovery commands name paths, so only
# text output prints them.
rig_doctor_platform_locks() {
  local platform kind lock line

  platform=$1
  RIG_DOCTOR_LOCK_FINDINGS=
  RIG_DOCTOR_LOCK_FAILURES=0
  RIG_DOCTOR_LOCK_WARNINGS=
  RIG_DOCTOR_LOCK_WARNING_COUNT=0
  RIG_DOCTOR_LOCK_RECOVERY=
  for kind in operation reconciliation; do
    case "$kind" in
      operation) rig_operation_lock_path "$platform" || return ;;
      reconciliation) rig_reconciliation_lock_path "$platform" || return ;;
    esac
    lock=$RIG_VALUE
    if [ -L "$lock" ] || { [ -e "$lock" ] && [ ! -d "$lock" ]; }; then
      RIG_DOCTOR_LOCK_FINDINGS="${RIG_DOCTOR_LOCK_FINDINGS}  ${kind}-lock: unsafe (not-a-lock-directory); owner=rig; action=inspect-state-directory"$'\n'
      RIG_DOCTOR_LOCK_FAILURES=$((RIG_DOCTOR_LOCK_FAILURES + 1))
      continue
    fi
    [ -d "$lock" ] || continue
    rig_platform_lock_owner "$lock"
    line="  ${kind}-lock: ${RIG_LOCK_CONTENTION} (owner-command:${RIG_LOCK_CONTENTION_COMMAND}); owner=rig"
    if [ "$RIG_LOCK_CONTENTION" = active ]; then
      RIG_DOCTOR_LOCK_WARNINGS="${RIG_DOCTOR_LOCK_WARNINGS}${line}; action=wait-for-owner"$'\n'
      RIG_DOCTOR_LOCK_WARNING_COUNT=$((RIG_DOCTOR_LOCK_WARNING_COUNT + 1))
    else
      RIG_DOCTOR_LOCK_FINDINGS="${RIG_DOCTOR_LOCK_FINDINGS}${line}; action=remove-lock-after-owner-exits"$'\n'
      RIG_DOCTOR_LOCK_FAILURES=$((RIG_DOCTOR_LOCK_FAILURES + 1))
      RIG_DOCTOR_LOCK_RECOVERY="${RIG_DOCTOR_LOCK_RECOVERY}  ${kind}-lock: rm -r -- $(printf '%q' "$lock")"$'\n'
    fi
  done
  RIG_DOCTOR_LOCK_FINDINGS=${RIG_DOCTOR_LOCK_FINDINGS%$'\n'}
  RIG_DOCTOR_LOCK_WARNINGS=${RIG_DOCTOR_LOCK_WARNINGS%$'\n'}
  RIG_DOCTOR_LOCK_RECOVERY=${RIG_DOCTOR_LOCK_RECOVERY%$'\n'}
}

rig_doctor_native_availability() {
  local executable state

  for executable in brew uv mise npm chezmoi mas; do
    if rig_executable_available "$executable"; then
      state=available
    else
      state=unavailable
    fi
    printf '  %s: %s; owner=environment; action=none\n' "$executable" "$state"
  done
}


# A retire-pending row names the one targeted apply that retires it. When the
# selection reuses its identity at a new locator, that target would reconcile
# the new declaration instead, so the row keeps the whole-apply action.
rig_retire_pending_action() {
  local kind id

  kind=$1
  id=$2
  RIG_VALUE=review-then-run-rig-apply
  rig_array_contains "$kind.$id" "${RIG_RESOURCE_PLAN_SECTIONS[@]+"${RIG_RESOURCE_PLAN_SECTIONS[@]}"}" &&
    return 0
  RIG_VALUE="review-then-run: rig apply --profile $RIG_RESOLVED_PROFILE --scope resources"
  [ "$kind" != firewall ] || RIG_VALUE="$RIG_VALUE --sudo"
  RIG_VALUE="$RIG_VALUE --target $kind:$id"
}
rig_command_doctor() {
  local profile findings incompatible xdg_findings tool_findings resource_findings port_findings skill_findings
  local environment_checks=0
  local index section_name state detail port owner action skill authority format information config_finding config_loaded
  local verbose profile_seen format_seen checks_passed checks_skipped checks_total checks_coverage

  local unmanaged_requested removal_findings warnings warning_count declaration managers gap
  unmanaged_requested=0
  removal_findings=
  warnings=
  managers=
  warning_count=0
  profile=
  format=text
  verbose=0
  profile_seen=0
  format_seen=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -h|--help)
        [ "$#" -eq 1 ] || rig_command_syntax_error doctor || return
        rig_command_help doctor
        return
        ;;
      --profile)
        if [ "$profile_seen" -eq 1 ] || [ "$#" -lt 2 ] || [ -z "$2" ]; then
          rig_command_syntax_error doctor
          return
        fi
        profile=$2
        profile_seen=1
        shift 2
        ;;
      --format)
        [ "$format_seen" -eq 0 ] || rig_command_syntax_error doctor || return
        case "${2:-}" in
          text|json) format=$2 ;;
          *)
            rig_command_syntax_error doctor
            return
            ;;
        esac
        format_seen=1
        shift 2
        ;;
      --unmanaged)
        [ "$unmanaged_requested" -eq 0 ] || rig_command_syntax_error doctor || return
        unmanaged_requested=1
        shift
        ;;
      --verbose)
        [ "$verbose" -eq 0 ] || rig_command_syntax_error doctor || return
        verbose=1
        shift
        ;;
      *)
        rig_command_syntax_error doctor
        return
        ;;
    esac
  done

  RIG_CAPTURED_ERROR=
  RIG_CAPTURE_ERROR=1
  if rig_load_config; then
    config_loaded=1
  else
    config_loaded=0
  fi
  RIG_CAPTURE_ERROR=0
  config_finding=
  if [ "$config_loaded" -eq 1 ]; then
    rig_resolve_operational_plan "$profile" load preloaded || return
  else
    config_finding="  ${RIG_CAPTURED_ERROR:-configuration could not be loaded}; owner=configuration; action=correct-configuration"
    RIG_RESOLVED_PROFILE=${profile:--}
    rig_diagnostic_platform
    RIG_RESOLVED_PLATFORM=$RIG_VALUE
  fi
  rig_effective_paths || return 2
  if [ "$config_loaded" -eq 1 ]; then
    for declaration in "${RIG_DEPRECATED_MAS_DECLARATIONS[@]+"${RIG_DEPRECATED_MAS_DECLARATIONS[@]}"}"; do
      warnings="${warnings}  ${declaration}: deprecated (homebrew-mas-alias); owner=configuration; action=declare-provider-mas-kind-app"$'\n'
      warning_count=$((warning_count + 1))
    done
    warnings=${warnings%$'\n'}
  fi
  tool_findings=
  resource_findings=
  port_findings=
  skill_findings=
  findings=0
  incompatible=0
  information=
  if [ "$config_loaded" -eq 0 ]; then
    findings=1
    RIG_DOCTOR_PRESENT=0
    RIG_DOCTOR_CATALOGUE_ONLY=0
    information=$(printf '  config path: %s\n  data path: %s\n  state path: %s\n  cache path: %s\n' \
      "$RIG_DIAG_CONFIG_HOME" "$RIG_DIAG_DATA_HOME" "$RIG_DIAG_STATE_HOME" "$RIG_DIAG_CACHE_HOME"; \
      rig_doctor_native_availability)
  else
    rig_observe_plan || return
    tool_findings=$RIG_VALUE
    rig_doctor_managers || return
    managers=$RIG_DOCTOR_MANAGERS
    warning_count=$((warning_count + RIG_DOCTOR_MANAGER_WARNING_COUNT))
    if [ -n "$RIG_DOCTOR_MANAGER_WARNINGS" ]; then
      warnings="${warnings}${warnings:+$'\n'}$RIG_DOCTOR_MANAGER_WARNINGS"
    fi
  findings=$RIG_DOCTOR_FINDINGS
  rig_doctor_command_line_tools
  if [ -n "$RIG_VALUE" ]; then
    tool_findings="$RIG_VALUE${tool_findings:+$'\n'}$tool_findings"
    findings=$((findings + 1))
  fi
  environment_checks=$RIG_DOCTOR_CLT_CHECKED
  if [ "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" -gt 0 ]; then
    rig_observe_resource_plan || return
    index=0
    while [ "$index" -lt "${#RIG_RESOURCE_PLAN_SECTIONS[@]}" ]; do
      section_name=${RIG_RESOURCE_PLAN_SECTIONS[$index]}
      state=${RIG_RESOURCE_PLAN_STATES[$index]}
      detail=${RIG_RESOURCE_PLAN_DETAILS[$index]}
      if [ "$state" != present ]; then
        resource_findings="${resource_findings}  ${section_name}: ${state} (${detail}); owner=provider; action=review-then-run-rig-apply"$'\n'
        findings=$((findings + 1))
      fi
      case "$section_name" in
        service.*|scheduled-job.*)
          if rig_resource_launch_blocker "$section_name"; then
            resource_findings="${resource_findings}  ${section_name}: unlaunchable (${RIG_VALUE}); owner=configuration; action=restore-launch-path"$'\n'
            # One item fails once, however many findings explain it.
            [ "$state" != present ] || findings=$((findings + 1))
          elif [ "$state" = present ] && rig_service_stale "$section_name"; then
            resource_findings="${resource_findings}  ${section_name}: stale (started-before-tool-change:${RIG_SERVICE_STALE_TOOL}); owner=provider; action=run-rig-upgrade"$'\n'
            findings=$((findings + 1))
          fi
          ;;
      esac
      index=$((index + 1))
    done
  fi
  index=0
  while [ "$index" -lt "${#RIG_STALE_RESOURCE_IDS[@]}" ]; do
    rig_retire_pending_action "${RIG_STALE_RESOURCE_KINDS[$index]}" "${RIG_STALE_RESOURCE_IDS[$index]}"
    resource_findings="${resource_findings}  ${RIG_STALE_RESOURCE_KINDS[$index]}.${RIG_STALE_RESOURCE_IDS[$index]}: drifted (retire-pending); owner=${RIG_STALE_RESOURCE_PROVIDERS[$index]}; action=$RIG_VALUE"$'\n'
    findings=$((findings + 1))
    index=$((index + 1))
  done
  resource_findings=${resource_findings%$'\n'}
  if [ "${#RIG_SELECTED_PORTS[@]}" -gt 0 ]; then
    rig_observe_ports || return
    index=0
    while [ "$index" -lt "${#RIG_SELECTED_PORTS[@]}" ]; do
      port=${RIG_SELECTED_PORTS[$index]}
      state=${RIG_PORT_STATES[$index]}
      detail=${RIG_PORT_DETAILS[$index]}
      if [ "$state" != present ]; then
        rig_get_value "port.$port" owner || return 2
        owner=$RIG_VALUE
        case "$state:$owner" in
          missing:service:*|missing:scheduled-job:*)
            action=start-owner
            if rig_resource_launch_blocker "${owner%%:*}.${owner#*:}"; then
              detail="$detail;cause:owner-unlaunchable"
              action=restore-owner-launch-path
            fi
            ;;
          missing:*) action=start-owner ;;
          drifted:*) action=correct-listener-scope ;;
          conflicting:*) action=stop-or-reconfigure-occupant ;;
          *) action=inspect-listener-observation ;;
        esac
        port_findings="${port_findings}  port.${port}: ${state} (${detail}); owner=${owner}; action=${action}"$'\n'
        findings=$((findings + 1))
      fi
      index=$((index + 1))
    done
    port_findings=${port_findings%$'\n'}
  fi
  if [ "${#RIG_SELECTED_SKILLS[@]}" -gt 0 ]; then
    rig_observe_skills || return
    index=0
    while [ "$index" -lt "${#RIG_SELECTED_SKILLS[@]}" ]; do
      skill=${RIG_SELECTED_SKILLS[$index]}
      state=${RIG_SKILL_STATES[$index]}
      detail=${RIG_SKILL_DETAILS[$index]}
      if [ "$state" != present ]; then
        rig_get_value "skill.$skill" authority || return 2
        authority=$RIG_VALUE
        case "$state:$detail" in
          missing:*) action=run-rig-apply ;;
          drifted:version-mismatch:*) action=reinstall-declared-version-with-rig-apply ;;
          drifted:*) action=review-source-and-run-rig-apply ;;
          *) action=inspect-native-authority ;;
        esac
        skill_findings="${skill_findings} skill.${skill}: ${state} (${detail}); owner=${authority}; action=${action}"$'\n'
        findings=$((findings + 1))
      fi
      index=$((index + 1))
    done
    skill_findings=${skill_findings%$'\n'}
  fi
  rig_observe_removals || return
  removal_findings=$RIG_REMOVAL_FINDINGS
  findings=$((findings + RIG_REMOVAL_FINDING_COUNT))
  rig_doctor_incompatible_tools "$RIG_RESOLVED_PROFILE" "$RIG_RESOLVED_PLATFORM"
  incompatible=$RIG_COUNT
  information=$RIG_VALUE
  if [ -n "$RIG_APPLICATION_INFORMATION" ]; then
    information="${information}${information:+$'\n'}$RIG_APPLICATION_INFORMATION"
    fi
  if [ "$unmanaged_requested" -eq 1 ]; then
    rig_collect_unmanaged || return
    index=0
    while [ "$index" -lt "${#RIG_UNMANAGED_IDENTITIES[@]}" ]; do
      information="${information}${information:+$'\n'}  undeclared: ${RIG_UNMANAGED_IDENTITIES[$index]}; owner=${RIG_UNMANAGED_PROVIDERS[$index]}; action=review-only"
      index=$((index + 1))
    done
    for detail in "${RIG_UNMANAGED_PROBLEMS[@]+"${RIG_UNMANAGED_PROBLEMS[@]}"}"; do
      information="${information}${information:+$'\n'}  inventory-unavailable: $detail"
    done
  fi
  rig_doctor_competing_autoupdate "$RIG_RESOLVED_PLATFORM"
  if [ -n "$RIG_VALUE" ]; then
    if [ -n "$information" ]; then
      information="${information}"$'\n'"$RIG_VALUE"
    else
      information=$RIG_VALUE
    fi
  fi
  fi
  xdg_findings=$(rig_doctor_path_finding config "$RIG_DIAG_CONFIG_HOME"; \
    rig_doctor_path_finding data "$RIG_DIAG_DATA_HOME"; \
    rig_doctor_path_finding state "$RIG_DIAG_STATE_HOME"; \
    rig_doctor_path_finding cache "$RIG_DIAG_CACHE_HOME")
  if [ -n "$xdg_findings" ]; then
    while IFS= read -r _; do findings=$((findings + 1)); done <<< "$xdg_findings"
  fi
  rig_doctor_platform_locks "$RIG_RESOLVED_PLATFORM" || return
  findings=$((findings + RIG_DOCTOR_LOCK_FAILURES))
  if [ -n "$RIG_DOCTOR_LOCK_WARNINGS" ]; then
    warnings="${warnings}${warnings:+$'\n'}$RIG_DOCTOR_LOCK_WARNINGS"
    warning_count=$((warning_count + RIG_DOCTOR_LOCK_WARNING_COUNT))
  fi
  RIG_APPLY_FAILURE_KEYS=(); RIG_APPLY_FAILURE_TIMES=(); RIG_APPLY_FAILURE_STATUSES=(); RIG_APPLY_FAILURE_AGES=()
  RIG_APPLY_HISTORY_UNAVAILABLE=
  RIG_RECEIPT_GAPS=()
  RIG_RECEIPT_REPAIR=
  if [ "$config_loaded" -eq 1 ]; then
    rig_history_project || return
    findings=$((findings + ${#RIG_APPLY_FAILURE_KEYS[@]}))
    # An applied resource missing from the receipt is not unhealthy now, but
    # Rig could no longer retire it once its declaration leaves the catalogue.
    rig_receipt_gaps || return
    for gap in "${RIG_RECEIPT_GAPS[@]+"${RIG_RECEIPT_GAPS[@]}"}"; do
      warnings="${warnings}${warnings:+$'\n'}  ${gap/:/.}: unreceipted (applied-per-history); owner=rig; action=run-receipt-repair"
      warning_count=$((warning_count + 1))
    done
  elif ! rig_history_load "$RIG_RESOLVED_PLATFORM"; then
    RIG_APPLY_HISTORY_UNAVAILABLE=$RIG_HISTORY_ERROR
  fi
  [ -z "$RIG_APPLY_HISTORY_UNAVAILABLE" ] || findings=$((findings + 1))

  # Counts use one evaluated item/configuration/path/history check as the unit,
  # not individual subprocess calls or progress events. Neutral selections skip.
  checks_total=6
  checks_skipped=0
  checks_coverage=configuration,xdg,apply-history,locks
  if [ "$config_loaded" -eq 1 ]; then
    checks_total=$((checks_total + ${#RIG_PLAN_TOOLS[@]} + ${#RIG_RESOURCE_PLAN_SECTIONS[@]} + \
      ${#RIG_STALE_RESOURCE_IDS[@]} + ${#RIG_SELECTED_PORTS[@]} + ${#RIG_SELECTED_SKILLS[@]} + \
      ${#RIG_APPLY_FAILURE_KEYS[@]} + ${#RIG_REMOVALS[@]} + incompatible + environment_checks))
    checks_skipped=$((RIG_DOCTOR_CATALOGUE_ONLY + incompatible))
    checks_coverage=configuration,xdg,tools,resources,ports,skills,apply-history,locks
  else
    # One dependent selection group could not be evaluated at all.
    checks_total=$((checks_total + 1))
    checks_skipped=1
  fi
  # Each held lock is one evaluated item; an absent lock adds no check.
  checks_total=$((checks_total + RIG_DOCTOR_LOCK_FAILURES))
  # A deprecated declaration or an active lock warns without failing a check.
  checks_total=$((checks_total + warning_count))
  checks_passed=$((checks_total - checks_skipped - findings - warning_count))
  rig_diagnostic_context || return

  if [ "$format" = json ]; then
    rig_json_envelope doctor
    printf ',"context":'
    rig_diagnostic_context_json
    [ "$findings" -eq 0 ] && state=healthy || state=unhealthy
    rig_json_field ',' verdict "$state"
    printf ',"checks":{"pass":%s,"warn":%s,"fail":%s,"skipped":%s,"unit":"item","coverage":' \
      "$checks_passed" "$warning_count" "$findings" "$checks_skipped"
    rig_json_escape "$checks_coverage"
    printf '"%s"' "$RIG_VALUE"
    printf ',"read_only":true,"freshness":"not-checked"}'
    [ "$findings" -eq 0 ] && state=true || state=false
    printf ',"healthy":%s' "$state"
    printf ',"summary":{"findings":%s,"present":%s,"catalogue_only":%s,"incompatible_platform":%s}' \
      "$findings" "$RIG_DOCTOR_PRESENT" "$RIG_DOCTOR_CATALOGUE_ONLY" "$incompatible"
    printf ',"historical_failure_count":%s' "${#RIG_APPLY_FAILURE_KEYS[@]}"
    printf ',"receipt_repair":'
    if [ -n "$RIG_RECEIPT_REPAIR" ]; then
      rig_json_escape "$RIG_RECEIPT_REPAIR"
      printf '"%s"' "$RIG_VALUE"
    else
      printf null
    fi
    printf ',"findings":{"configuration":'
    rig_json_lines "$config_finding"
    printf ',"xdg":'
    rig_json_lines "$xdg_findings"
    printf ',"tools":'
    rig_json_lines "$tool_findings"
    printf ',"removals":'
    rig_json_lines "$removal_findings"
    printf ',"resources":'
    rig_json_lines "$resource_findings"
    printf ',"ports":'
    rig_json_lines "$port_findings"
    printf ',"skills":'
    rig_json_lines "$skill_findings"
    printf ',"locks":'
    rig_json_lines "$RIG_DOCTOR_LOCK_FINDINGS"
    printf '},"managers":'
    rig_json_lines "$managers"
    printf ',"warnings":'
    rig_json_lines "$warnings"
    printf ',"information":'
    rig_json_lines "$information"
    if [ "$verbose" -eq 1 ]; then
      printf ',"diagnostics":'
      rig_doctor_diagnostics "$config_loaded" json || return
    fi
    rig_history_json
    printf '}\n'
    [ "$findings" -eq 0 ]
    return
  fi
  printf 'Verdict: %s\nProfile: %s\nSelected platform: %s\n' \
    "$([ "$findings" -eq 0 ] && printf healthy || printf unhealthy)" \
    "$RIG_RESOLVED_PROFILE" "$RIG_RESOLVED_PLATFORM"
  rig_diagnostic_context_text
  printf 'Scope: read-only declared setup health; package updates not checked\nCoverage: %s\nChecks: pass=%s warn=%s fail=%s skipped=%s (unit=item)\n' \
    "$checks_coverage" "$checks_passed" "$warning_count" "$findings" "$checks_skipped"
  if [ -n "$config_finding" ]; then
    printf 'Configuration findings:\n%s\n' "$config_finding"
  fi
  if [ -n "$xdg_findings" ]; then
    printf 'XDG findings:\n%s\n' "$xdg_findings"
  fi
  if [ -n "$managers" ]; then
    printf 'Managers:\n%s\n' "$managers"
  fi
  if [ -n "$tool_findings" ]; then
    printf 'Tool findings:\n%s\n' "$tool_findings"
  fi
  if [ -n "$removal_findings" ]; then
    printf 'Removal findings:\n%s\n' "$removal_findings"
  fi
  if [ -n "$resource_findings" ]; then
    printf 'Resource findings:\n%s\n' "$resource_findings"
  fi
  if [ -n "$port_findings" ]; then
    printf 'Port findings:\n%s\n' "$port_findings"
  fi
  if [ -n "$skill_findings" ]; then
    printf 'Skill findings:\n%s\n' "$skill_findings"
  fi
  if [ -n "$RIG_DOCTOR_LOCK_FINDINGS" ]; then
    printf 'Lock findings:\n%s\n' "$RIG_DOCTOR_LOCK_FINDINGS"
  fi
  if [ -n "$RIG_DOCTOR_LOCK_RECOVERY" ]; then
    printf 'Lock recovery (once no apply, upgrade or removal is running):\n%s\n' "$RIG_DOCTOR_LOCK_RECOVERY"
  fi
  if [ -n "$warnings" ]; then
    printf 'Warnings:\n%s\n' "$warnings"
  fi
  if [ -n "$RIG_RECEIPT_REPAIR" ]; then
    printf 'Receipt repair (re-applies only these resources; retires nothing):\n  %s\n' "$RIG_RECEIPT_REPAIR"
  fi
  if [ -n "$information" ]; then
    printf 'Information:\n%s\n' "$information"
  fi
  rig_history_print || return
  printf 'Summary: findings=%s present=%s catalogue-only=%s incompatible-platform=%s\n' \
    "$findings" "$RIG_DOCTOR_PRESENT" "$RIG_DOCTOR_CATALOGUE_ONLY" "$incompatible"
  if [ "$verbose" -eq 1 ]; then
    rig_doctor_diagnostics "$config_loaded" text || return
  fi
  if [ "$findings" -eq 0 ]; then
    rig_outcome_note healthy "findings=0 present=$RIG_DOCTOR_PRESENT"
  else
    rig_outcome_note unhealthy "findings=$findings"
  fi
  [ "$findings" -eq 0 ]
}
