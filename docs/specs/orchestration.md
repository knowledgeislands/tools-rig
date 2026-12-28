# Profile and provider orchestration — RIG-ORCH

This area of the [Rig Specifications](_index.md) defines profile and provider orchestration beneath the catalogue model in [PDR-KI-TOOL-RIG-001](../decisions/PDR-KI-TOOL-RIG-001-catalogue-led-working-setup.md). Provider execution follows [ADR-KI-TOOL-RIG-005](../decisions/ADR-KI-TOOL-RIG-005-provider-execution-contract.md) and the trust boundary in [XDR-KI-TOOL-RIG-001](../decisions/XDR-KI-TOOL-RIG-001-executable-provider-boundary.md).

## Profiles

### RIG-ORCH-001 — Configurable default profile

Rig MUST allow a user to name a default profile. In item-owned selection, every selectable declaration that omits `profiles` MUST belong to that configured profile, not to a hard-coded `default` identity or every profile.

_Conformance:_ conforming

_Verify:_ Bats tests create isolated configuration, invoke Rig without an explicit profile, and assert only configured default tools are selected.

_Evidence:_ Catalogue query and operational command tests resolve the configured default without mutating it.

### RIG-ORCH-002 — Explicit profile selection

Rig MUST allow a user to select a non-default configured profile without changing the stored default.

_Conformance:_ conforming

_Verify:_ Bats tests invoke two named profiles against the same isolated configuration and assert their resolved selections remain independent.

_Evidence:_ `rig_resolve_profile` accepts an explicit profile independently of the stored default; command tests cover `--profile` parsing.

### RIG-ORCH-018 — Declared apply prerequisites

Apply MUST preflight the selected plan before mutation. It MAY defer a missing built-in manager when the selected tool providing it occurs earlier in the dependency-ordered plan through a declared or derived edge. With no selected providing tool, the fixed Homebrew-to-mise, Homebrew-to-mas, mise-node-to-npm and mise-uv-to-uv prerequisite matrix MUST remain the fallback for explicitly required tools. Homebrew MUST be observed, MUST NOT be installed and MUST NOT be deferred. Rig MUST recheck manager availability before dependent dispatch and MUST NOT suppress unrelated preflight failures. Targeted apply MUST retain absent manager prerequisites from its selected dependency closure and MUST NOT infer unselected manager tools. Rig MUST NOT read a Brewfile or manage Homebrew autoupdate policy.

_Conformance:_ conforming

_Verify:_ Isolated Bats fixtures exercise successful, invalid and dry-run behavior without changing the live workstation.

_Evidence:_ `tests/rig-bootstrap-staging.bats` retains fixed-matrix staging and executable rechecks; `tests/rig-managers.bats` covers derived deferral through an arbitrary custom installation, targeted closure, Homebrew observation and refusal to defer Homebrew.

### RIG-ORCH-007 — Profile composition

Rig MUST allow a profile to inherit other declared profiles explicitly and MUST expand required tool relationships transitively. Resolution MUST fail when a selected tool supports the active platform but one of its required tools does not.

_Conformance:_ conforming

_Verify:_ Bats tests compose nested profiles and required tools, assert one de-duplicated resolved tool set, and reject an active-platform tool with an unavailable required tool.

_Evidence:_ `tests/rig.bats` resolves nested profiles and transitive requirements into one sorted set and rejects incompatible required tools.

### RIG-ORCH-008 — Invalid profile graph

Rig MUST reject unknown profile references, unknown tool references, and profile or required-tool cycles before invoking a provider.

_Conformance:_ conforming

_Verify:_ Bats table tests exercise every invalid graph class and assert status 2 with an empty provider-call log.

_Evidence:_ `rig_validate_cycles` rejects profile and required-tool cycles before resolution; `tests/rig.bats` covers cycles and unknown references.

## Providers

### RIG-ORCH-003 — Native provider authority

Rig MUST delegate observation and state changes to the selected provider rather than maintain a competing package or installation database, with the narrow application presence and updater exception in RIG-ORCH-041.

_Conformance:_ conforming

_Verify:_ Bats tests substitute recording providers and assert Rig forwards native kind, locator, and literal arguments without interpreting provider state.

_Evidence:_ Provider observation and application delegate native state while retaining no persistent observed installation database.

### RIG-ORCH-004 — Capability-aware actions

Rig MUST derive a built-in provider's supported operations from its internal registry. For an external provider, Rig MUST report a missing allowed observation as unavailable without invocation and MUST reject a missing allowed mutation during full-plan preflight before mutation. Configuration MUST NOT grant or remove built-in operations.

_Conformance:_ conforming

_Verify:_ Bats tests built-ins with no capability declarations and removes exact external `observe` and `apply` allowances to assert status 1 or preflight status 2 respectively with no extension invocation.

_Evidence:_ `rig_provider_has_capability` derives built-in operations from the registry and reads external allow-lists only after model validation; `tests/rig-model-boundaries.bats` proves configuration cannot grant or remove built-in operations.

### RIG-ORCH-005 — Dependency order

Rig MUST order selected bound-tool work dependency-first, using bytewise tool identity to break ties.

_Conformance:_ conforming

_Verify:_ Bats configures a graph whose dependency order differs from lexical order and asserts the exact invocation sequence.

_Evidence:_ `rig_build_plan` emits a stable dependency-first work plan consumed by status and apply.

### RIG-ORCH-006 — Initial provider classes

Rig MUST provide built-in Homebrew, mas, uv, mise, npm, chezmoi, direct-download, launchd, macOS application inventory, macOS defaults, and semantic Dock integrations without provider declarations. It MUST support providers explicitly declared with `adapter = "custom"` without requiring an unselected extension's executable. A selected custom provider that omits `executable` MUST resolve exactly `${RIG_DATA_HOME}/providers/PROVIDER-ID`; an explicit executable MUST take precedence.

_Conformance:_ conforming

_Verify:_ Bats tests exercise every built-in through fakes without provider tables, exercise explicit and exact conventional extension executables, and run unrelated profiles while unselected native and extension executables are absent.

_Evidence:_ `rig_builtin_provider_adapter`, `rig_provider_executable`, `rig_custom_provider_executable`, `rig_launchd_observe_resource`, and `rig_macos_application_inventory` implement the provider classes; `canonical built-in providers are implicit and infer their capabilities`, `custom provider default executable covers every trust-boundary invocation`, and the launchd and typed macOS Bats tests cover each class.

### RIG-ORCH-017 — Built-in native command matrix

Built-in adapters MUST preserve each provider argument and tool `install.argument` as one literal native argument and MUST use the following command matrix, where configured provider arguments precede the native command and installation arguments precede the locator:

- Homebrew `formula`: `brew list --formula --versions OBSERVED_IDENTITY` to observe and `brew install --formula LOCATOR` to apply. With a minimum-version policy, apply MUST use native `brew upgrade --formula LOCATOR` for an installed formula below the floor and MUST skip mutation when the observation satisfies the floor.
- Homebrew `cask`: `brew list --cask --versions OBSERVED_IDENTITY` to observe and `brew install --cask LOCATOR` to apply.
- mas `app`: `mas list` with exact numeric identity matching to observe and `mas install LOCATOR` to apply. No Homebrew provider argument or environment applies to it.
- uv `tool`: `uv tool list` with exact package identity matching to observe and `uv tool install --python-preference only-managed LOCATOR` to apply. A declaration's own `install.arguments` MAY pin a Python with `--python VERSION` and keeps the managed default; an argument `--python-preference`, `--managed-python` or `--no-managed-python` replaces it. A tool whose environment directory exists in `uv tool dir` while its interpreter does not MUST observe as `drifted` with detail `interpreter-missing`, not `missing`, and apply MUST then add `--reinstall` to the install.
- mise `tool`: `mise which EXECUTABLE` to observe and `mise install LOCATOR` to apply. Rig MUST observe each `install.executables` name in declared order, or by default the single locator with a trailing `@VERSION` removed; an `@` that begins a scoped package name is not a version. The tool MUST be `present` only when every observation exits 0. Observation MUST stop at the first non-zero exit: exit 1 is `missing`, with detail `missing-executable:NAME` when `install.executables` is declared, and any other exit is `unknown` with `exit:N`.
- npm `global`: `npm list --global --depth=0 LOCATOR` to observe and `npm install --global LOCATOR` to apply.
- chezmoi `target`: `chezmoi status --path-style=absolute -- LOCATOR` to observe and `chezmoi apply -- LOCATOR` to apply.
- direct-download `executable`: local destination and checksum inspection to observe; `curl --fail --location --proto =https --proto-redir =https --silent --show-error --output TEMP HTTPS_LOCATOR`, SHA-256 verification, executable mode, and sibling rename to apply.
- direct-download `signed-release`: local command version observation; authenticated checksum manifest, archive digest and strict member verification before one staged home-only command replacement. No provider mutation occurs for a satisfying version.

Signed-release apply MUST verify the manifest's detached Ed25519 signature against the declared regular local public-key file before parsing the manifest or requesting an archive. It MUST fail closed when the key or installed OpenSSL verifier is unavailable, unsupported or invalid, without SHA-256-only fallback. Downloads MUST restrict initial and redirected protocols to HTTPS. The release base MUST supply `<name>-checksums.txt`, its `.sig` and `<name>-<version>-<target>.tar.gz` under `/releases/download/<version>/`. Authenticated manifests MUST contain LF-terminated `format=<name>-release-checksums-v1` and `version=<version>` headers followed by one to four unique supported-target rows with lowercase SHA-256 digests, two spaces and exact versioned archive names, including the selected target. Supported targets MUST be `darwin-arm64`, `darwin-x64`, `linux-arm64` and `linux-x64`; unavailable targets MUST fail rather than select another archive.

Signed-release apply MUST reject altered archives and any archive whose ordered members are not exactly two regular files, `<name>` and `man/<name>.1`. Links, directories, duplicate members, extra members, absolute paths and traversal MUST fail before materialising a command. It MUST stream only the command to sibling staging, verify the staged `--version` matches the selected release, recheck destination safety and perform one final rename. The existing writable parent and destination ancestry MUST be inside HOME without symbolic links; existing destinations MUST be regular files. Failures MUST preserve an existing destination, leave no partial command and remove staging. The manual member MUST be verified as part of the archive but MUST NOT be installed by this kind. `RIG_ARCH` MAY select arm64/aarch64 or x64/x86_64/amd64; unsupported architectures MUST fail before downloads. `RIG_OPENSSL` MAY name the installed verifier. Status MUST report the observed version with its exact pin or minimum policy, or unknown when a version cannot be established.

For a Homebrew formula or cask, `OBSERVED_IDENTITY` MUST be the terminal token of a possibly tap-qualified locator and `LOCATOR` MUST remain the complete authored value. An explicit documented provider `executable` override MUST replace the matrix default. Built-in observation and application MUST be available from Rig's provider registry without a capability declaration.

_Conformance:_ conforming

_Verify:_ Bats fake executables record exact native argument boundaries for every built-in kind, including provider and installation arguments containing spaces, and provider fixtures record each mise executable observation.

_Evidence:_ `rig_prepare_builtin_invocation`, `rig_observe_provider`, `rig_observe_mise_tool`, `rig_apply_provider`, and `rig_apply_direct_download` implement the native matrix; `built-in adapters observe dry-run and apply with exact native commands`, Homebrew identity, uv extras, and direct-download Bats tests compare exact invocation boundaries, and the three mise tests in `tests/rig-provider-fixtures.bats` cover declared executables, the cargo backend and the versionless default. Signed-release verification order, tampering, platform targets, atomic failure cleanup and version reporting are covered by `tests/rig-signed-release.bats` and `rig_apply_signed_release`.

### RIG-ORCH-009 — Platform installation selection

Rig MUST select the tool's single declared installation when materialisation is requested on a compatible active platform and MUST reject an incompatible installation. Installation metadata with no `install.platforms` value or value `any` is compatible with every platform; other platform values match exactly.

_Conformance:_ conforming

_Verify:_ Bats tests resolve compatible and `any` tool installations, then assert incompatible installation metadata fails before provider invocation.

_Evidence:_ `tests/rig.bats` covers exact, `any`, incompatible, and catalogue-only installation declarations without invoking providers unexpectedly.

### RIG-ORCH-010 — Literal extension arguments

Rig MUST invoke an external provider as one resolved executable with each configured provider and tool installation argument preserved as a literal argument boundary. Resolution MUST use only the explicit executable or exact `${RIG_DATA_HOME}/providers/PROVIDER-ID` conventional path and MUST NOT search, copy, generate, or recursively discover executables.

_Conformance:_ conforming

_Verify:_ Bats tests record extension arguments containing spaces and shell metacharacters across every invocation surface, exercise explicit and exact conventional executable resolution, and assert no shell interpretation or directory discovery occurs.

_Evidence:_ `rig_custom_provider_executable` resolves one explicit or conventional path and `rig_prepare_provider_invocation` constructs a Bash indexed argument array; Bats verifies paths, spaces, globs, and command syntax remain inert.

### RIG-ORCH-011 — Ordered failure boundary

After a work unit fails, Rig MUST suppress only its transitive dependants, identify a blocking tool when one exists, and continue independent work. A resource-local preflight finding MUST fail only that resource, MUST prevent its invocation, and MUST NOT block an independent tool or resource. Configuration, provider trust, executable availability, platform, and shared state-boundary failures MUST remain fatal before `rig apply` mutation, because those commands converge a dependency-ordered plan. `rig upgrade` dispatch independent per-task operations and instead bound an availability finding to its own task under RIG-ORCH-024.

_Conformance:_ conforming

_Verify:_ Bats fails a prerequisite and a resource-local preflight check, then asserts dependants are skipped, the locally failed resource is not invoked, and independent work completes; shared preflight failures still prevent every mutation.

_Evidence:_ `rig_plan_blocker`, `rig_preflight_apply`, and apply result arrays retain failure detail and bound suppression to the failed branch; `tests/rig.bats` and `tests/rig-macos.bats` cover dependency and resource-local boundaries.

### RIG-ORCH-014 — Versioned extension-provider protocol

For external tool observation and application, Rig MUST invoke the explicitly declared provider as `EXECUTABLE [PROVIDER_ARGUMENT ...] rig-provider-v1 VERB PROVIDER TOOL KIND LOCATOR [INSTALL_ARGUMENT ...]`, with `VERB` exactly `observe` or `apply`. Rig MUST insert `rig-provider-v1`; it MUST NOT accept that marker from user configuration or pass it to a built-in provider.

_Conformance:_ conforming

_Verify:_ Bats records every argument for observation and application and compares the version marker, verb, identities, installation data, and argument order.

_Evidence:_ `rig_prepare_custom_invocation` and `rig_prepare_provider_invocation` implement the extension installation protocol, while recording-provider tests compare its argument boundaries.

### RIG-ORCH-015 — Extension observation response boundary

Rig MUST accept external-provider observation stdout only as one supported state token, mapping invalid output to `unknown` with `invalid-response` and a non-zero exit to `unknown` with `exit:N`.

_Conformance:_ conforming

_Verify:_ Bats exercises every state token, invalid, empty, multiline, and non-zero provider responses.

_Evidence:_ `rig_command_status` parses the isolated protocol channel and retains provider-native failure status as detail.

### RIG-ORCH-016 — Extension application diagnostic boundary

Rig MUST reserve stdout for its deterministic application report and route external-provider application stdout and stderr to Rig's stderr.

_Conformance:_ conforming

_Verify:_ Bats redirects command channels separately and asserts provider diagnostics never contaminate Rig's stdout table and summary.

_Evidence:_ `rig_command_apply` redirects provider stdout to stderr while leaving provider stderr on the same diagnostic channel.

### RIG-ORCH-019 — Provider progress channel

Operational configuration, resolution, planning, preflight, observation, materialisation, lifecycle and export phases MUST report progress on stderr. On supported terminal stderr with usable geometry of at least eight rows and sixty columns, automatic progress MUST use a width-bounded two-line bottom footer for Rig-owned phases and single native-capable items, containing command, resolved selection (or pending selection), phase, completed/total work, qualified target and phase-local outcome counts. On those supported terminals, multi-item native-capable phases MUST instead use compact durable handoff headers naming each target, consequential scope, one-based ordinal and unchanged completed count, without reserving footer rows or emitting routine per-item success events; skips, failures and one truthful final phase summary MUST remain visible. The footer MUST remain present only while Rig owns the terminal; before a native-capable item, including observation or preflight, Rig MUST clear its owned rows, restore full scrolling margins and a safe cursor position, and disclose the item and consequential scope in a durable header. The native invocation MUST retain its stdin, direct diagnostic output and exit semantics; Rig MUST NOT mediate or redraw over that execution. The footer MAY return only after the semantic item returns. Native output lacking a final newline MAY be followed by a separating newline without inspecting or altering the native stream.

Redirected stderr, unsupported or dumb terminals, unavailable geometry and insufficient dimensions MUST use stable line-oriented events. Explicit `RIG_PROGRESS=lines` MUST retain those events, `always` MAY enable declaration-query progress, `never` MUST suppress Rig-authored progress, and automatic declaration-only queries MUST remain quiet. Geometry MUST be re-evaluated at safe rendering boundaries, without asynchronous native-time redraw, alternate-screen use, cursor hiding, terminal-mode changes or additional runtime dependencies. Where resize or reflow makes old footer coordinates uncertain, Rig MUST restore margins without erasing uncertain content and MAY leave prior footer text in scrollback. Configuration-group exit, ungrouped phase completion, failure and handled HUP/INT/TERM MUST restore terminal ownership, including in buffered-report subprocesses; uncatchable termination is outside that guarantee.

Complete, failure-free phases that remain in footer mode MUST finish without a durable success summary. Failed, interrupted, incomplete and failed-item phases MUST retain truthful summaries, as MUST phases using line output or falling back to it. Consecutive owned configuration phases MUST share one footer reservation rather than accumulate per-phase blank rows. This grouping MUST end on every configuration-loader return and MUST NOT retain terminal ownership across native work or final reports.

Enumerable work MUST retain its declared denominator, leave completed counts unchanged while running, and advance exactly once after success, skip or failure. Counts MUST NOT imply elapsed-time completion. Failure and interruption MUST produce truthful phase counts and preserve signal-compatible exit status. Rig-authored labels MUST use fixed phase terms and validated public identifiers, never arbitrary paths, locators, arguments, environment payloads, titles, observed details, credentials or native output. Reports and exported data MUST remain byte-stable independently of display mode.

_Conformance:_ conforming

_Verify:_ Isolated Bats and PTY fixtures compare stdout and stderr separately; prove bottom anchoring, width bounds, resize and fallback, native handoff including ANSI and no-final-newline diagnostics, nested suspension, counts, privacy, scope, terminal restoration, interruption and unchanged text/JSON reports across the public commands. Configuration-group fixtures compare one versus several phases for fixed spacing, quiet successful completion and cleanup on errors, mode changes and group return.

_Evidence:_ `rig_progress_footer_render`, `rig_progress_suspend`, `rig_progress_resume` and `rig_progress_cleanup` implement bounded terminal ownership; native-capable phases yield by default, with explicit owned configuration/resolution phases. `rig_progress_end` keeps successful footer completion transient, while the scoped `rig_load_config` wrapper reuses one reservation and guarantees cleanup. Isolated terminal tests in `tests/rig-progress.bats` and output-contract groups in `tests/rig-output-contract.bats` cover the interactive and report-producing commands, including a controlling-terminal prompt and unchanged native failure status. Native-batch fixtures verify compact ordinal/completed headers, suppression of routine successes, retained skips/failures and summaries, direct ANSI and partial lines, prompt input, resize, interruption and zero footer reservations; explicit lines and redirected stderr retain detailed events. The fixture-only screen model is bounded evidence, not universal terminal emulation.

## Declared provider actions

## Operational resources

### RIG-ORCH-020 — Resource profile resolution

Composed profiles MUST select services, scheduled jobs, settings, and Dock layouts in addition to tools. Every managed resource `requires` entry MUST select that tool and its transitive requirements for the active platform. Resource work MUST be ordered deterministically after the dependency-ordered tool plan; an unavailable or failed required tool MUST suppress only its dependent resource.

_Conformance:_ conforming

_Verify:_ Bats tests select resources directly and through composed profiles, assert required tools enter the plan, compare stable resource ordering, and exercise dependent and independent failures.

_Evidence:_ `rig_select_profile`, `rig_select_resource`, `rig_sort_selected_resources`, and `rig_resource_blocker` resolve and order resources after tools; `operational resources resolve through profiles and remain inert in queries`, `apply and bootstrap scopes stage tools and resources independently`, and resource failure tests cover selection and suppression.

### RIG-ORCH-021 — Extension resource protocol

For external resource observation, application, and retirement, Rig MUST invoke `EXECUTABLE [PROVIDER_ARGUMENT ...] rig-provider-v1 VERB PROVIDER RESOURCE-ID RESOURCE-KIND LOCATOR [FIELD=VALUE ...]`. `VERB` MUST be `observe-resource`, `apply-resource`, or `retire-resource`. Selected declarations MUST use ordered literal field records, repeating array keys in declaration order and supplying documented policy defaults. External providers MUST allow the exact corresponding operation. Observation accepts only the standard five state tokens. Built-in providers MUST receive equivalent resolved data through internal calls without `rig-provider-v1`.

_Conformance:_ conforming

_Verify:_ Recording-provider Bats tests assert exact verbs, identities, repeated key order, metacharacter and leading-dash boundaries, default fields, capability rejection, observation tokens, and native failure detail.

_Evidence:_ `rig_append_resource_fields`, `rig_prepare_resource_invocation`, `rig_observe_resource`, `rig_apply_resource`, and `rig_retire_resource` implement the external protocol; `resource status and dry-run use literal provider records without mutation` and `resource apply records managed identities and retires deleted declarations` compare its literal records and outcomes.

### RIG-ORCH-023 — Built-in macOS resource adapters

On macOS, Rig MUST observe, apply, and retire launchd services and scheduled jobs through its built-in launchd adapter; MUST observe and apply typed macOS defaults through its built-in settings adapter; MUST observe and apply semantic Dock order through its built-in Dock adapter; MUST inventory native application bundles through its built-in read-only application source; and MUST observe, apply, and retire tailnet-only firewall declarations through its built-in `macos-pf` adapter. These integrations MUST require no provider or action declarations and MUST remain unavailable without mutation on other platforms. Every rendered property list MUST open with a comment naming Rig and the declaration it was rendered from, and a resource MAY declare `associated-applications` whose bundle identifiers Rig renders as `AssociatedBundleIdentifiers` for the platform to present as it chooses. Replacing a loaded resource MUST NOT leave it unloaded: Rig MUST observe that the native domain has released the resource before it loads the replacement, and MUST report a wait that exceeds its bound as a resource failure rather than loading over a resource that is still terminating. Applying a launchd resource whose installed property list is byte-identical to the rendered one and whose load state is the declared one MUST change nothing: no unload, rewrite or load. Rig MUST NOT unload a launchd job whose running process is the invoking Rig process or one of its ancestors, such as the server behind the terminal Rig runs in; it MUST report that resource as failed with a message naming the label and the process, and leave its property list and load state as they were. The `macos-pf` adapter MUST render, beneath Apple's `com.apple/*` anchor point, a child anchor at `/etc/pf.anchors/LOCATOR` that passes each declared port on `lo0`, from `100.64.0.0/10` to the machine's own tailnet IPv4 address and from `fd7a:115c:a1e0::/48` to its own tailnet IPv6 address, then blocks that port from anywhere else. Rig MUST discover both addresses read-only from `ifconfig` at every observation and apply, taking the one IPv4 address in `100.64.0.0/10` and the one IPv6 address in `fd7a:115c:a1e0::/48` from the single interface that carries an address in `fd7a:115c:a1e0::/48`; no such interface, more than one, or a missing or repeated family MUST leave the address undiscoverable, and then apply MUST install and rewrite nothing. The match names no interface, because Tailscale's interface name changes per machine and per boot, so it is tailnet-only by address, not authenticated Tailscale ingress: macOS accepts a packet for a local address on any interface, and a host on the same local network that sends to the machine's tailnet address through that network, from its own `100.64.0.0/10` address as carrier-grade NAT and some hotspots assign or from a forged tailnet source, still passes the rule for TCP and UDP alike; when the sender's address is on the local subnet, the reply leaves through the local network and a TCP connection completes. A host that only scans the local network's addresses no longer reaches the port. The adapter also renders a system LaunchDaemon at `/Library/LaunchDaemons/LOCATOR.plist` that runs `/sbin/pfctl -E -a com.apple/LOCATOR -f /etc/pf.anchors/LOCATOR` at load and whenever `/etc/pf.conf` changes. Every rendered rule MUST name a declared port. It MUST mutate only through the attended grant's `sudo -n`, in this order: `pfctl -n -f` on the rendered anchor, root-owned `0644` installation of each changed file, bootout of a loaded daemon it replaces, `launchctl bootstrap system`, `pfctl -E -a com.apple/LOCATOR -f`, and a reread with `pfctl -a com.apple/LOCATOR -s rules` that MUST match the rendered rules. A parse failure MUST install nothing. Retirement MUST boot out the daemon, flush only its own anchor, and remove only its own two files, leaving pf enabled. The adapter MUST NOT edit `/etc/pf.conf`, call `socketfilterfw`, disable pf, or flush an anchor it does not own. Every system path MUST resolve beneath an optional `RIG_SYSTEM_ROOT`, defaulting to `/`, while the rendered content names the real paths; `RIG_IFCONFIG_COMMAND` MAY replace `/sbin/ifconfig`.

_Conformance:_ conforming

_Verify:_ Bats fakes native macOS commands and filesystem surfaces to compare exact observation, dry-run, apply, retirement, inventory, platform-gating, and literal argument behaviour without any external-provider executable or provider table.

_Evidence:_ `rig_launchd_observe_resource`, `rig_launchd_apply_resource`, `rig_launchd_retire_resource`, `rig_setting_observe`, `rig_setting_apply`, `rig_dock_observe`, `rig_dock_apply`, and `rig_macos_application_inventory` implement the four built-in surfaces; `rig_launchd_render_plist` emits the ownership comment and the associated bundle identifiers; `rig_launchd_unload` waits for the domain to release a label before `rig_launchd_apply_resource` bootstraps its replacement; `rig_launchd_apply_resource` observes first and leaves a present resource alone, and `rig_launchd_unload` refuses a job whose process `rig_process_is_caller_ancestor` finds in Rig's ancestry, which `built-in launchd leaves an unchanged loaded resource alone` and `built-in launchd refuses to unload the job that hosts rig` cover; the built-in launchd test and all four `tests/rig-macos.bats` tests cover reconciliation and inventory without extension dispatch. `rig_firewall_apply`, `rig_firewall_retire` and `tests/rig-firewall.bats` cover the `macos-pf` adapter's ordered argv, its no-op, parse and reread failures, and its retirement order; `rig_firewall_tailnet_addresses` discovers the own addresses, and the same tests cover a local-network `100.64.0.0/10` address never being chosen, each undiscoverable shape, and apply installing nothing without an address.

### RIG-ORCH-045 — Built-in Linux nftables firewall adapter

On Linux, Rig MUST observe, apply, and retire `linux-nftables` firewall declarations through its built-in adapter, with no provider or action declaration, and MUST leave the adapter unavailable without mutation on other platforms. It MUST render a rules file at `/etc/rig/firewall/LOCATOR.nft` and a systemd unit at `/etc/systemd/system/LOCATOR.service`, each opening with a comment naming Rig and the declaration. The rules file MUST declare and then delete the table `inet rig_NAME`, where NAME is the locator with each `.` and `-` replaced by `_`, before defining it, so one `nft -f` replaces it atomically. Its one base chain MUST hook `input` at `priority filter` with `policy accept` and, for each declared port, accept it on `iif "lo"` and between addresses that are both in `100.64.0.0/10` or both in `fd7a:115c:a1e0::/48`, then drop it from anywhere else; every rule MUST name a declared port. The unit MUST be a `oneshot` with `RemainAfterExit=yes` whose `ExecStart` runs `/usr/sbin/nft -f` on the rules file and whose `ExecStop` deletes only its own table, ordered with `DefaultDependencies=no`, `Wants=network-pre.target`, `After=nftables.service ufw.service`, `Before=network-pre.target shutdown.target`, `Conflicts=shutdown.target` and `WantedBy=multi-user.target`. It MUST mutate only through the attended grant's `sudo -n`, in this order: `nft -c -f` on the rendered rules, root-owned `0644` installation with `install -D` of each changed file, `systemctl daemon-reload` when the unit changed, `systemctl enable` when the unit is not enabled or changed, `systemctl restart`, and a reread with `nft list table inet rig_NAME` that MUST match the rendered rules once comments, the replace preamble and whitespace are normalised. A check failure MUST install nothing; a present resource whose reread matches MUST be a no-op. Retirement MUST run `systemctl disable --now` when the unit file exists, delete its own table only when `nft list table` finds it, remove only its own two files and run `systemctl daemon-reload`. The adapter MUST NOT run `ufw` or `iptables`, edit `/etc/nftables.conf`, flush the ruleset, or touch another table. Every system path MUST resolve beneath an optional `RIG_SYSTEM_ROOT`, while the rendered content names the real paths; `RIG_NFT`, `RIG_SYSTEMCTL` and `RIG_SS_COMMAND` MAY replace the native executables.

_Conformance:_ conforming

_Verify:_ Bats fakes `sudo`, `nft`, `systemctl` and `ss` with `RIG_PLATFORM=linux` and compares golden rendering, the exact ordered argv, the no-op, check and reread failures, a refused or absent grant, retirement order and a failed retirement's retained receipt, and asserts that no log names `ufw`, `iptables`, `/etc/nftables.conf`, a flush or another table.

_Evidence:_ `rig_nftables_render_rules`, `rig_nftables_render_unit`, `rig_nftables_apply`, `rig_nftables_retire` and `tests/rig-firewall-linux.bats` implement and cover the adapter.

### RIG-ORCH-046 — Built-in observe-only menu bar adapter

On macOS, Rig MUST observe `macos-menu-bar` layouts through its built-in adapter with no provider or action declaration, and MUST leave the adapter unavailable without invocation on other platforms. The adapter MUST declare observation only. Apply, including dry-run and a targeted apply, MUST record a selected menu bar layout as `skipped` with detail `observe-only`, MUST print that its icons are reordered by Command-dragging them, MUST invoke no native command for it, MUST NOT count it as a failure and MUST record no apply history or receipt for it. `rig show` and `rig explain` MUST report the layout as observe-only. A custom provider that lacks resource apply MUST still fail apply preflight; observe-only applies only to built-in adapters that declare observation without apply.

_Conformance:_ conforming

_Verify:_ Bats runs dry-run, targeted and complete apply against an isolated `defaults` fixture and asserts exit status zero, the skipped row and message, and an empty native log, and checks the observe-only marker in show text, JSON and explain output.

_Evidence:_ `rig_resource_observe_only`, the observe-only branch of the apply loop in `src/rig/23-application.bash`, the `macos-menu-bar:resource-observe` capability and `tests/rig-menu-bar.bats`.

### RIG-ORCH-047 — Upgrade result file

The file MUST be `${RIG_STATE_HOME:-${XDG_STATE_HOME:-$HOME/.local/state}/rig}/last-upgrade.json`, one per machine, UTF-8 JSON, schema version 1, written after every `rig upgrade` run that is not a dry run (attended or unattended) and never by a dry run. Its members are `schema` (1), `rig`, `finished_at` (UTC, `YYYY-MM-DDTHH:MM:SSZ`), `host`, `profile`, `platform`, `unattended`, `result` (`succeeded` or `incomplete`), `status` (the exit status), `counts` (`planned`, `completed`, `waiting`, `failed`, `unavailable`, `skipped`), `waiting` and `completed`. Each `completed` entry has `item`, `provider`, `type` (`formula` or `cask` for Homebrew, `skill` for a skill, otherwise the provider's adapter name such as `mas`, `uv`, `mise` or `npm`), `from` and `to` (Homebrew versions; null when the provider does not report them). Each `waiting` entry, one for every row that is `waiting`, `failed` or `unavailable` (except an App Store row that is current, or whose `mas` or `mas outdated` is unavailable), has the same members plus `kind` (`open-app`, `installer-password`, `interactive-app-store` or `failure`), `label` (plain words), `reason` (the row detail, such as `app-open:Orca.app`, `installer-needs-person`, `interactive-required` or `exit:5`), `action` (one sentence for the person) and `command` (a command to run, or null). `rig upgrade --json` carries the same rows additively: a top-level `upgrade` member with `waiting` and `completed` arrays whose entries have exactly the members above, so the output and the file agree; every earlier member is unchanged, and a dry run carries the planned rows it can see. A reader sees the state as of `finished_at`: with a nightly run the file can be about 24 hours old, and older after a missed run, so a reader shows `finished_at` with it.

_Conformance:_ conforming

_Verify:_ Isolated Bats fixtures in `tests/rig-lifecycle.bats` read the file and the JSON output after open-app, installer, App Store and failure rows.

_Evidence:_ `rig_write_last_upgrade_json`, `rig_build_upgrade_json` and `tests/rig-lifecycle.bats`.

### RIG-ORCH-024 — Declaration-scoped upgrades

`rig upgrade` MUST advance selected provider-managed Homebrew, mas, uv, mise and npm tools and supported Skills CLI skills through fixed native operations. It MUST NOT invoke Homebrew Bundle or provider-wide maintenance. Unavailable executables and unsupported operations MUST remain visible per task, while independent work continues. Native dependencies MAY change as part of a declared provider operation; Rig MUST NOT remove unknown packages or dispatch a second package list. Before dispatching Homebrew work, `rig upgrade` (dry run included) MUST read `brew outdated` for formulae and casks, MUST report a declared Homebrew item that is not outdated as `skipped` with `current`, and MUST report every Homebrew task `unavailable` with `outdated-check-failed` when that read fails. Rig MUST NOT upgrade a cask whose application bundle is running, or whose artifacts include an installer package, so that no open application is quit and no password is requested; it MUST report such a cask as `waiting` with `app-open:NAME` or `installer-needs-person`, count it in the summary, and leave the exit status at success, and a later run upgrades it once nothing prevents it. A uv tool whose environment's interpreter no longer exists MUST be reinstalled from its declaration, with its declared arguments, rather than upgraded. A zero native exit MUST NOT by itself make a task `completed`: for a uv tool, mise tool, npm global or Skills CLI skill, Rig MUST read a bounded structured fingerprint before and after the native operation (the tool's `uv tool list` line, the `mise which` path of each observed executable, the `npm list --global --depth=0` output, or the skill's entry in the Skills CLI global lock), MUST report a task whose fingerprint is absent afterwards as `failed` with `not-installed`, MUST report one whose fingerprint is unchanged as `skipped` with `current`, and MUST report `completed` only when the fingerprint changed or the provider gave no fingerprint to compare. A nonzero native exit MUST remain `failed` with `exit:STATUS`. Rig MUST NOT parse native output text to decide these outcomes. The prohibition on provider-wide maintenance does not stop `rig upgrade` from upgrading outdated Homebrew items that no declaration names: it MUST read `brew outdated --formula --verbose` and `brew outdated --cask --greedy-auto-updates --verbose`, MUST upgrade each outdated undeclared formula and cask one at a time through `brew upgrade --formula NAME` or `brew upgrade --cask NAME` under the same waiting rules, and MUST upgrade a declared self-updating cask that Homebrew lists as outdated under those rules; it MUST NOT run `brew cleanup`, `brew autoremove` or any removal. An undeclared row reports detail `upgrade-undeclared`. In an unattended run, `rig upgrade` MUST read `mas outdated` once before it decides about any App Store application: it MUST mark an application `interactive-required` only when `mas outdated` lists its identity, MUST report one that is not listed as `skipped` with `current`, and MUST report one whose `mas` is absent or whose `mas outdated` fails as `unavailable` without listing it under `waiting`. After every run that is not a dry run, `rig upgrade` MUST replace `last-upgrade.json` in Rig's state directory atomically, described in RIG-ORCH-047. After its tasks it MUST also restart each running service whose tool it has made newer than the service's process, as RIG-ORCH-048 requires.

_Conformance:_ conforming

_Verify:_ Isolated Bats fixtures exercise successful, invalid and dry-run behavior without changing the live workstation.

_Evidence:_ `rig_collect_lifecycle_tasks`, `rig_execute_lifecycle_task`, `rig_upgrade_fingerprint`, `rig_write_last_upgrade_json`, `tests/rig-lifecycle.bats` and `tests/rig-skills.bats` cover declaration-scoped dispatch, outcomes by effect, undeclared Homebrew upgrades and the result file.

### RIG-ORCH-025 — Artifact lifecycle ownership

Rig MUST treat declared artifacts as observation-only state. `rig apply` and `rig upgrade` MUST NOT derive or invoke an artifact generator from configuration. Provider lifecycle work MAY create an artifact as a native side effect, but creation, update, and removal remain the native tool's responsibility and are not separate Rig work items.

_Conformance:_ conforming

_Verify:_ Bats proves artifact declarations do not add provider invocations, progress steps, or dry-run work and that unknown artifact lifecycle fields fail closed.

_Evidence:_ `rig_command_apply` and `rig_run_lifecycle_tasks` operate only on provider work; `tests/rig-artifacts.bats` covers observation independently.

### RIG-ORCH-026 — Complete profiles and safe views

Rig MUST resolve item membership through the selected profile and its explicit inheritance closure, then close tool dependencies transitively. A complete profile MUST be eligible for mutation. A view MUST reject `apply`, `upgrade`, and capture proposals; MUST NOT inherit a complete profile; and MUST reject a dependency that has not explicitly opted into the view closure.

_Conformance:_ conforming

_Verify:_ Bats compares complete, inherited, and public view selections, then attempts every profile-aware mutating lifecycle and an implicit dependency disclosure.

_Evidence:_ `rig_resolve_profile`, `rig_validate_view_closure`, and the lifecycle command gates implement the distinction; `tests/rig-profile-authority.bats` exercises resolution and rejection.

### RIG-ORCH-027 — Resolved native-target conflicts

Rig MUST reject two selected services or scheduled jobs sharing a provider locator, two selected settings sharing a provider domain and key, more than one selected Dock layout for the same provider, or two selected firewall declarations with the same provider restricting the same protocol and port. It MUST permit those alternatives to coexist when no resolved profile selects them together.

_Conformance:_ conforming

_Verify:_ Bats resolves each mutually exclusive alternative successfully and a composed contradictory selection unsuccessfully for every native target class.

_Evidence:_ `rig_resource_native_target` and `rig_validate_selected_native_targets` validate only `RIG_SELECTED_RESOURCE_SECTIONS`; `tests/rig-profile-authority.bats` covers locator, setting, and Dock conflicts, and `tests/rig-firewall.bats` and `tests/rig-firewall-linux.bats` cover a shared firewall port for each provider.

### RIG-ORCH-028 — Operation scope disclosure

Every mutating lifecycle report MUST identify its declaration scope before provider execution. Dry-run and live output MUST use the same classification. Capture MUST identify its output as a proposal rather than applied configuration.

_Conformance:_ conforming

_Verify:_ Isolated Bats fixtures exercise successful, invalid and dry-run behavior without changing the live workstation.

_Evidence:_ `rig_command_apply`, `rig_run_lifecycle_tasks` and `rig_command_capture` implement the scope boundary; lifecycle, adoption and profile-authority tests exercise it.

### RIG-ORCH-029 — Deterministic platform variant selection

For a selected tool with `variant.ID.*` declarations, Rig MUST select exactly one variant matching the active platform before installation or artifact observation. A matching variant MUST contribute its installation and artifact data to the existing tool identity; it MUST NOT create another catalogue item. Profile resolution MUST reject zero or multiple matches before provider work. Platform-neutral publication resolution MUST omit all installation and artifact variant data rather than selecting host-private materialisation details.

_Conformance:_ conforming

_Verify:_ Resolve one tool on macOS and Linux, compare selected provider installations and observed artifacts, reject uncovered and overlapping platforms, and inspect public output.

_Evidence:_ `rig_select_tool_variants`, `rig_resolve_profile`, and `rig_observe_tool_artifacts` consume one selected variant; `tests/rig-human-config.bats` covers both platforms and publication isolation.

### RIG-ORCH-030 — Resource dependency order and failure boundary

Rig MUST close selected qualified resource dependencies transitively and order the selected resource plan topologically. When more than one ready resource exists, bytewise section identity MUST provide deterministic order. A failed or skipped resource MUST suppress its transitive resource dependants with a qualified `blocked-by` detail while independent resources continue. Tool requirements MUST remain before the resource graph. A resource dependency MUST NOT grant provider capability or introduce executable configuration.

_Conformance:_ conforming

_Verify:_ Bats selects a cross-kind dependency chain in declaration-independent order, injects a dependency failure, and checks that only transitive dependants are blocked.

_Evidence:_ `rig_select_resource`, `rig_sort_selected_resources`, `rig_resource_blocker`, and `rig_observe_resource_plan` implement closure, order, and propagation; `tests/rig-human-config.bats` covers the graph.

### RIG-ORCH-031 — Read-only macOS listener observation

On macOS, Rig MUST inspect selected private TCP allocations through one cached built-in listener snapshot for each command, MUST aggregate IPv4 and IPv6 records to the least-safe observed scope, and MUST optionally report undeclared listeners through `rig status --unmanaged`. Rig MUST find the native tools it observes with, `lsof`, `ps` and the firewall probe's `netstat`, by one rule: the explicit `RIG_LSOF_COMMAND`, `RIG_PS_COMMAND` or `RIG_NETSTAT_COMMAND` override, then `PATH`, then the fixed system directories `/usr/sbin`, `/sbin`, `/usr/bin` and `/bin`, which `RIG_NATIVE_TOOL_DIRS` replaces for fixtures, so a run under launchd, cron or any other minimal `PATH` observes as an interactive run does. When no location names `lsof`, Rig MUST report observation unavailable with the detail `lsof-missing`; on other platforms or when the native source fails, Rig MUST report observation unavailable. Rig MUST NOT open, reserve, close, kill, or otherwise mutate a socket, and port declarations MUST NOT enter apply plans or reconciliation receipts.

_Conformance:_ conforming

_Verify:_ Bats uses a deterministic `lsof -F` fake, asserts one exact read-only invocation across selected and unmanaged reporting, proves no real sockets are opened, verifies apply and dry-run omit ports, and runs status under a `PATH` of `/usr/bin:/bin` alone with the fake standing in the fallback directory, then with no fallback, asserting `lsof-missing`.

_Evidence:_ `rig_load_listeners`, `rig_print_unmanaged_listeners`, and private-port tests implement the bounded built-in source and no-mutation boundary.

### RIG-ORCH-032 — User-level skill authority lifecycle

Rig MUST materialise full apply plans in tools → skills → resources order and MUST expose `skills` as an explicit scope. Skills CLI operations MUST invoke a deliberately installed `skills` executable directly with literal arguments and bounded JSON parsing, never unqualified `npx`; KI MUST NOT be invoked; local authority MUST canonicalise real non-symlink source and runtime roots, enforce component containment, revalidate immediately before mutation, and create only a missing leaf symlink without replacing a collision; runtime and plugin authorities MUST be observation-only. Apply MUST observe each Skills CLI skill first and invoke nothing for one that is `present`; it MUST install a skill declaring `version` as `skills add SOURCE#VERSION`, the Skills CLI's own ref form. Only `rig upgrade` MAY advance selected Skills CLI skills, and it MUST report a pinned skill `skipped` with `pinned:VERSION` without invoking `skills update` for it. Profile deselection MUST NOT update or remove skills.

_Conformance:_ conforming

_Verify:_ Isolated Bats fakes prove literal CLI arguments, pinned `SOURCE#VERSION` installs from either a `version` field or a parsed source suffix, no reinstall of a present skill, the upgrade skip for a pin, no KI invocation, canonical local containment and collision preservation, tools → skills → resources ordering, explicit update, and absence of removal in apply and upgrade.

_Evidence:_ `rig_preflight_skills`, `rig_apply_skill`, `rig_run_skill_apply`, `rig_collect_lifecycle_tasks`, and `tests/rig-skills.bats` implement and verify the lifecycle.

### RIG-ORCH-033 — Equivalent observation snapshots

Within one command, Rig MAY reuse a built-in provider observation only when the executable and every literal native argument are identical. Reuse MUST remain in memory, preserve each item's dependency and artifact evaluation and progress step, MUST NOT apply to custom-provider observations, and MUST NOT persist provider state as a competing authority.

_Conformance:_ conforming

_Verify:_ Bats supplies two uv tools whose exact native observation command is identical, proves one invocation, and verifies independent exact-identity results for both tools.

_Evidence:_ `rig_capture_observation_invocation` keys the command-local snapshot by executable and length-delimited literal arguments; `tests/rig-performance.bats` covers reuse and per-tool interpretation.

### RIG-ORCH-034 — Unattended lifecycle execution

`rig upgrade` MUST accept `--unattended`, and no other command may. The flag MUST preserve target selection, dependency order, the per-task outcome vocabulary and aggregate exit-status semantics.

Every native upgrade invocation in an unattended run MUST take its standard input from `/dev/null`, and Rig MUST export `NONINTERACTIVE=1` for the Homebrew adapter. Selected mas `app` bindings MUST be reported `unavailable` with detail `interactive-required` before native invocation. Other native failures MUST retain the `failed` outcome and native exit detail, while independent targets continue; an unavailable or failed task MUST produce aggregate status 1. Mixed App Store, Homebrew cask and Homebrew formula tasks MUST retain separate results in the unattended report rather than sharing a manifest outcome.

Standard-input EOF does not prevent a native program from using a controlling terminal, graphical authentication or an independent credential helper. The flag does not impose a timeout or supervise native processes, and Rig does not infer that an ordinary failure requires credentials.

Rig MUST NOT schedule the run, notify anyone about it, or acquire a runtime dependency in order to do either. A person schedules it by declaring a `scheduled-job` resource whose program is `rig upgrade --unattended`, and a wrapper reads the report under [RIG-STATE-030](state.md#rig-state-030--unattended-last-run-report). Rig MUST report an observed competing auto-update agent it did not declare as doctor information only, and MUST NOT install, modify, or remove it.

_Conformance:_ conforming

_Verify:_ Isolated Bats asserts the flag's grammar, native stdin EOF despite supplied caller input, Homebrew's noninteractive flag, and separate persisted results for an excluded App Store target, failed cask and successful formula. Interactive and dry-run cases prove App Store dispatch remains available and previews preserve state. Doctor tests assert the information line leaves exit status unchanged.

_Evidence:_ `rig_command_lifecycle`, `rig_lifecycle_requires_person`, `rig_run_lifecycle_tasks`, `rig_execute_lifecycle_task` and `rig_doctor_competing_autoupdate` implement the bounded contract; mixed Homebrew, interactive, dry-run and stdin fixtures in `tests/rig-lifecycle.bats` verify independent execution and persisted rows, while `tests/rig.bats` covers doctor information.

### RIG-ORCH-035 — Exact apply targets

`rig apply` MUST accept repeatable exact `--target ID` selectors for entries in its resolved complete profile and MUST reject an unknown selector with exit status 2 before provider dispatch. A selector and `--scope` MUST compose by intersection. A `port:ID` selector MUST select its declared owner for reconciliation within the owner's scope; the port itself remains observational and MUST NOT be materialised.

_Conformance:_ conforming

_Verify:_ Bats selects one and several tools, rejects a typo with an empty provider log, intersects a resource target with tools scope, and selects a private port's owner without port mutation.

_Evidence:_ `rig_apply_select_targets` filters the fully resolved plan; `tests/rig.bats` covers exact selection, unknown rejection, scope intersection, and the port boundary.

### RIG-ORCH-036 — Target prerequisite closure

A targeted apply MUST include each transitive declared prerequisite that is not observed `present`, preserve dependency-first dispatch, and identify requested and dependency-included entries separately in its report. An already-present prerequisite MUST NOT be dispatched merely because its dependant was selected. If `--scope` excludes a missing prerequisite, Rig MUST reject the target before dispatch rather than apply it without that prerequisite.

_Conformance:_ conforming

_Verify:_ Bats supplies present and missing tool and resource prerequisites, asserts dispatch order and target/dependency rows, checks that present prerequisites are absent from the targeted plan, and rejects a resource-only target with a missing tool prerequisite before invocation.

_Evidence:_ `rig_apply_mark_dependencies` observes and closes tool and resource requirements; targeted tool and resource tests in `tests/rig.bats` verify the resulting rows and calls.

### RIG-ORCH-037 — Narrow reconciliation state boundary

A targeted apply MUST NOT retire stale resources it does not name or record un-applied declarations as reconciled. It MUST NOT acquire the resource reconciliation lock when its filtered plan contains no resource work.

A `service:ID`, `scheduled-job:ID` or `firewall:ID` target that the resolved profile does not select MUST be accepted only when it is retire-pending, meaning the platform receipt lists that kind and identity at a provider, kind and locator the catalogue no longer declares for the platform; any other unselected target MUST still be rejected as unknown, including a receipted resource the catalogue still declares. Within the resources scope such a target MUST make that resource's receipt rows the run's only retirement work and MUST retire them through the same preflight, dry-run preview, withholding, failure and receipt rules as an untargeted apply under RIG-STATE-019 and RIG-STATE-020, reporting the rows with target scope. Retirement of a launchd resource with no loaded job and no property list MUST complete and drop its row.

_Conformance:_ conforming

_Verify:_ Bats selects one of two resources and inspects the receipt and provider calls; a tool-only target runs against an intentionally held fixture reconciliation lock. Retire-pending target cases preview a retirement without a provider call or receipt change, retire one of two undeclared rows, reject a target neither selected nor receipted, a non-receipted kind and a still-declared deselected resource, intersect with tools scope, keep the row after a failed retirement, and drop the row of a launchd job with nothing loaded and no property list while unloading and removing a loaded one.

_Evidence:_ `rig_apply_select_targets` and `rig_apply_retire_pending_target` admit only selected or retire-pending targets, `rig_apply_keep_retire_targets` narrows stale-resource work to the named retirements, `rig_write_resource_receipt` records the completed part of the filtered resource plan and carries forward every existing record it did not retire, and `tests/rig.bats` verifies the receipt and lock boundary.

### RIG-ORCH-038 — Reviewed Homebrew adoption

Capture MUST use read-only Homebrew inventory for formulae installed on request and installed casks, distinguish declared from unmanaged identities across the whole catalogue, and require explicit selected identities and human-provided category, purpose and rationale for complete proposals. It MUST emit additive TOML on stdout or into a new review file outside active configuration. It MUST NOT overwrite authored files, install software, infer rationale, or remove declarations absent from the current machine. Unsupported providers MUST be rejected explicitly.

Capture MUST permit discovery for legacy central-membership configurations but MUST reject proposals that would mix central and item-owned membership. The diagnostic MUST direct the user to migrate membership or adopt manually, rather than generating invalid configuration.

_Conformance:_ conforming

_Verify:_ Exercise discovery, duplicate and ambiguous identities, unsafe paths, literal metadata, failed inventory and dry-run with inert Homebrew fixtures.

_Evidence:_ `rig_command_capture`, `rig_homebrew_inventory` and `tests/rig-adoption.bats` implement the selective proposal contract.

### RIG-ORCH-039 — Bounded retirement observation

Retired-application observation MUST inspect only explicitly declared application/data/package locations and exact bundle-ID conventional data candidates, without recursive enumeration, data-content reads, mutation or symlink traversal at any path component. Application matching MUST use exact native bundle identity, never a display-name substring. Reports MUST distinguish ordinary missing, inaccessible, symlink, mismatched and unavailable evidence without claiming that a failed existence check rules out all macOS privacy or access restrictions; declared package association and conventional candidate attribution MUST NOT be presented as verified ownership. Other platforms MUST report unavailable observation without macOS probes.

Optional last-used metadata MUST come only from an exact matched application and retain its native source and partial-evidence caveat. Missing, malformed or unavailable metadata MUST NOT be interpreted as never used, and filesystem modification time MUST NOT substitute for usage evidence.

_Conformance:_ conforming

_Verify:_ Isolated native-command fakes cover identity match/mismatch, unreadable ancestry, symlinked ancestors and bundle metadata, absent/failed native commands, uncertain timestamps, Linux isolation and unchanged filesystem sentinels.

_Evidence:_ `src/rig/26-retired-applications.bash` implements bounded observation; `tests/rig-retired-applications.bats` verifies exact identity, uncertainty, platform isolation and no mutation.

### RIG-ORCH-040 — Application CLI reconciliation

Apply and supported tool upgrades MUST reconcile explicitly declared application CLIs after their owning installer succeeds. A provider-owned unhealthy companion MUST use native Homebrew cask reinstall without adding force before verifying the result; a link-owned companion MUST create only a missing leaf link to an executable source and MUST preserve occupied or mismatched destinations. Preflight MUST reject unsafe or unwritable destination parents before installer work, revalidation MUST precede link creation, and native failure or an unhealthy result MUST fail the owning tool. Apply dry-run MUST describe companion ownership and conditional repair without mutation or native installer invocation; deselection MUST NOT remove companion links.

_Conformance:_ conforming

_Verify:_ Bats fixtures prove installation order, conditional native repair, healthy repetition, read-only previews, conflict preservation, permissions, native and ineffective-repair failures, post-upgrade repair and cleanup of a directory arriving during link creation.

_Evidence:_ `rig_preflight_tool_clis` and `rig_apply_tool_clis` join the existing provider and upgrade boundaries; `tests/rig-app-clis.bats` supplies isolated filesystem and native-installer evidence.

### RIG-ORCH-041 — Application updater authority

Apply MUST skip a healthy self-updating application without invoking its installer and MUST install it only when its artifact is missing. A managed application source mismatch or damaged self-updating artifact MUST skip mutation with an incomplete outcome. Upgrade MUST report self-updating applications as successful skips in attended and unattended runs, and MUST NOT invoke their upgrade or adopt operations. A satisfied self-updating application MUST satisfy dependencies of subsequent tasks.

_Conformance:_ conforming

_Verify:_ run isolated application-policy and source fixtures.

_Evidence:_ `rig_application_policy`, `rig_observe_application` and `rig_application_apply_skip`; `tests/rig-application-updates.bats` covers public observation and mutation outcomes.

### RIG-ORCH-042 — Previewed explicit native removal

`rig remove` MUST preview selected explicit removal declarations by default. Mutation MUST require `--apply`, display its selected native-removal preview before literal `remove` confirmation and reobserve presence after confirmation. Refusal, EOF, undeclared targets and uncertain observations MUST remove nothing. Missing items MUST skip; independent native outcomes MUST remain visible and failures MUST keep an incomplete result. Native commands MUST be `brew uninstall --formula|--cask LOCATOR`, `uv tool uninstall NAME`, `npm uninstall --global LOCATOR`, `mise uninstall LOCATOR`, or, for a mas `app`, existing-grant-only `sudo -n -- mas uninstall ID`. Rig MUST NOT acquire privilege, add force/zap/data deletion, infer removal from deselection, or automatically add retired-application declarations. Native managers retain their own uninstall semantics.

_Conformance:_ conforming

_Verify:_ Stub fixtures assert exact argv, preview/refusal/confirmation, missing and unknown observations, privilege refusal, independent outcomes and absence of implicit uninstall.

_Evidence:_ `rig_command_remove_impl`, `rig_remove_native` and `tests/rig-software-removal.bats` cover the fixed native contract.

### RIG-ORCH-043 — Attended native sudo session

Only explicit `apply --sudo` MUST acquire an administrator grant, and only when scoped selected work may use it. A selected firewall declaration MUST count as such work only when its unprivileged observation is not present; a stale firewall receipt row always counts. Preview, empty and fully satisfied selections MUST explain that no prompt is needed and MUST NOT authenticate. Actual work MUST require terminal stdin and perform native `sudo -v` once, before the next progress footer and before any task, followed by `sudo -n -v` to check grant reuse. Rig MUST NOT read, store, pipe or supply a password. An owned loop MUST refresh only with `sudo -n -v`, every 30 seconds by default, with a validated 1–60 second `RIG_SUDO_REFRESH_SECONDS` override. Normal, failed and catchable interrupted exits MUST stop and wait for the keeper and sleep child; an absent backend owner MUST stop refresh. Cleanup MUST NOT invalidate other native grants. Refusal or an unusable grant MUST dispatch no task; refresh failure MUST stop further tasks after any inflight native operation settles. Native timestamp, revocation and authentication policies remain authoritative; no sudoers or askpass change is permitted.

_Conformance:_ conforming

_Verify:_ Terminal and stub fixtures cover validation/refresh argv, no-work and dry-run, refusal/non-terminal use, refresh failure, native failure, all catchable interruption signals, owner disappearance, child cleanup and progress ownership.

_Evidence:_ `rig_sudo_start`, `rig_sudo_guard`, `rig_sudo_cleanup`, apply/capture/reconciliation cleanup and `tests/rig-sudo-session.bats` implement the owned session boundary; `tests/rig-firewall.bats` proves a present firewall prompts for nothing and a refused grant dispatches nothing.

### RIG-ORCH-044 — Native default-application assignment

Default applications MUST follow their catalogue tool in existing tools → skills → resources ordering and targeted prerequisite closure. A catalogue-only owner MAY satisfy the dependency only through its healthy matching application artifact; failed native installation MUST block assignment. The fixed adapter MUST use static JavaScript through macOS osascript, pass declarations as literal argv, observe through Launch Services, resolve extensions to content types and assign file types with all roles or URL schemes by bundle identifier. Apply MUST skip an already correct handler. A changed assignment MUST register the verified declared application, call the corresponding native setter and reobserve the effective result. A setter that succeeds while the previous handler is still observed is awaiting native confirmation: apply MUST reobserve until the declared handler is observed or a bounded wait is spent, `RIG_HANDLER_CONFIRMATION_TIMEOUT` seconds when set, else 120 at a terminal and 0 unattended, polling every `RIG_HANDLER_CONFIRMATION_INTERVAL` seconds (default 2), and MUST record the handler as applied once the person accepts the prompt; an unattended apply MUST fail at once saying nothing waited for the prompt, and a spent wait MUST fail saying the prompt was declined or not answered, since the two are indistinguishable by observation. Native failure, invalid evidence or any other ineffective assignment MUST keep apply incomplete. Rig MUST NOT bypass macOS consent, acquire duti/a runtime SDK, remove the previous app, change per-file overrides or reset handlers on deselection. Dry-run MUST NOT invoke handler copy, register or set functions.

_Conformance:_ conforming

_Verify:_ Isolated native/installer stubs prove exact selector arguments, install-before-assignment ordering, blocked failed owners, correct-handler no-op, dry-run/read-only boundaries, setter failure, an unattended apply failing at once, a confirmation observed on a later poll recorded as applied with no second apply, and a declined or unanswered prompt failing once the bounded wait is spent. Compile and reflect the embedded bridge without calling live handler functions.

_Evidence:_ `rig_default_application_native`, `rig_default_application_apply`, generic resource dispatch and `tests/rig-default-applications.bats` verify the fixed native boundary against available SDK signatures.

### RIG-ORCH-048 — Services follow their tool's version

A selected service that declares a subject `tool` (RIG-CONF-016), is a `launchd` job and wants to run is current only while its process started after its tool's installed form last changed. Rig MUST observe the tool's change time only where its provider can show one: for an installed Homebrew formula, the newest modification time among the directories under `brew --cellar FORMULA`, which every install, upgrade and reinstall creates. A tool of any other kind, an unreadable keg or an unreadable process age MUST leave the service unjudged, never stale. A running service MUST be stale when its job's process, found through `launchctl print`, has run longer than the time since that change plus two seconds of rounding slack. `rig doctor` MUST report each stale service among its resource findings as `service.ID: stale (started-before-tool-change:TOOL); owner=provider; action=run-rig-upgrade`, count it as one failed item, and remain read-only. After the tasks of every `rig upgrade` run that is not a dry run, whether attended or `--unattended`, Rig MUST restart each stale service: it unloads the job through the same graceful `launchctl bootout` and wait as `rig apply`, loads the plist already installed through `launchctl bootstrap`, and succeeds only once the job runs under a different process within `RIG_LAUNCHD_RESTART_TIMEOUT` seconds (default 30). It MUST refuse a job whose process hosts the running Rig. It MUST report one row per restart, `service.ID`, `launchd`, `completed` with `restart-after:TOOL` or `failed` with `restart-failed:DETAIL`, MUST count a failure as failed and exit non-zero, and MUST restart nothing that is not stale, so a repeated run is idempotent. A dry run MUST list as `planned` the services that are stale now and those whose tool has a planned upgrade, and MUST invoke nothing. The restart relation MUST be declared by the subject `tool` alone; a service that names no tool is never restarted by `rig upgrade`, and Rig MUST NOT run a tool's own stop command or name a tool or label in its executable.

_Conformance:_ conforming

_Verify:_ Isolated Bats fixtures with Homebrew, `launchctl` and `ps` stubs prove a stale finding that leaves doctor read-only, no finding for a fresh, unlinked or unobservable service, a graceful restart in an attended and an unattended upgrade, an idempotent repeat, a dry-run plan for a stale service and for a service whose tool is about to upgrade, and a failed bootstrap reported and failing the run.

_Evidence:_ `rig_tool_changed_epoch`, `rig_process_age_seconds`, `rig_service_restartable` and `rig_service_stale` observe staleness; `rig_launchd_restart` and `rig_lifecycle_restart_services` repair it; `tests/rig-service-currency.bats` covers the clause.

## Reserved

- RIG-ORCH-012, RIG-ORCH-013, RIG-ORCH-022
