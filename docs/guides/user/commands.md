# Choose a Rig command

Rig configuration describes the setup you want. Providers install or observe their part of it. There is no Brewfile to keep in sync with Rig.

## Command synopsis

- `rig init [-n|--dry-run]`
- `rig repair [--output PATH]`
- `rig show [ITEM] [--profile NAME] [--all] [--category ID] [--format text|json] [--json]`
- `rig status [--profile NAME] [--problems] [--unmanaged] [--retired] [--format text|json] [--json]`
- `rig doctor [--profile NAME] [--verbose] [--format text|json] [--json]`
- `rig diag [--full]`
- `rig apply [--profile NAME] [--scope tools|skills|resources|all] [--target ID]... [-n|--dry-run] [--sudo] [--format text|json] [--json]`
- `rig remove [--profile NAME] [--target ID] [-n|--dry-run] [--apply] [--format text|json] [--json]`
- `rig upgrade [--profile NAME] [-n|--dry-run] [--unattended] [--format text|json] [--json]`
- `rig capture [ITEM...] [--provider homebrew] [--profile NAME] [--category ID] [--purpose TEXT] [--rationale TEXT] [--output FILE] [-n|--dry-run]`
- `rig export --profile NAME --output DIRECTORY [--title TEXT] [--base-url URL]`
- `rig completion bash|zsh`
- `rig help [COMMAND]`

Use `rig help COMMAND` or `rig COMMAND --help` for command-local details. Item lookup cannot be combined with selection filters, except `--profile` with a Dock target; `--all` and `--profile` are alternative selections. The optional `--profile` selects configuration; it is not a separate lifecycle.

Every command reads its options the same way. A long option's value follows it as the next word or after `=`, so `--profile=work` equals `--profile work`, and the word after a value option is always its value. `--json` is the same as `--format json`; scripts may use either. `-n` is the same as `--dry-run`. `--` ends the options, so `rig show -- --all` looks up an item named `--all`. A misused option exits 2 with the command's usage.

## Set up configuration

`rig init` creates a minimal unversioned default configuration. It does not inspect or install software, overwrite existing configuration, or adopt what happens to be installed. Preview with `rig init --dry-run`. For a valid older configuration carrying `schema = 1`, `rig repair` previews the source with that obsolete line removed. `rig repair --output PATH` writes the repaired source to a new file outside active configuration; review it and replace the named source manually. Ordinary commands never rewrite configuration, and unknown or invalid legacy shapes receive no repair proposal.

Add categories and declarations to the resulting file, or use capture to prepare reviewed additions. See [Get started](getting-started.md).

## Understand intent

`rig show` displays the selected setup: tools, skills, resources and private ports. `rig show --all` browses all catalogue tools, including unselected ones. `rig show --category ID` filters selected tools; combine it with `--all` to filter the whole tool catalogue.

`rig show ITEM` explains one declaration, including purpose, rationale, relationships and native ownership. Qualify non-tool identities, such as `skill:caveman`, `service:daemon`, `setting:screenshots` or `port:api`. For a Dock target, `--profile NAME` (or the default profile) explains which items that profile includes, in order, and which it excludes and why. These queries never invoke providers.

Human-readable tables preserve identifiers and wrap descriptive values rather than abbreviating them. Interactive tables use the terminal's current width; when the columns cannot fit, entries use a labelled, stacked layout. Exceptionally long identifiers remain intact even when wider than the terminal. Redirected output is plain and deterministic, using a 120-column budget independent of `COLUMNS`; unavailable terminal geometry uses the same fallback. Use `--json` for lossless structured values.

Human cells show terminal control characters and malformed UTF-8 bytes as visible escapes, never executable terminal sequences. Valid UTF-8 characters are kept intact and conservatively budgeted at two display cells per non-ASCII code point, so combining marks and joined emoji can leave extra room. On an exceptionally small terminal, preserving a single wide glyph or identifier takes precedence over the width budget. JSON retains the original values.

## Compare with the machine

`rig status` compares declared intent with observed state. It is not a package-outdated check or an exact mutation plan. `--problems` narrows the display without changing the verdict. `--unmanaged` also asks supported inventory sources about undeclared items; unavailable inventory is reported, not interpreted as empty. Homebrew inventory covers formulae installed on request and installed casks, not all transitive dependencies. macOS application discovery does not imply Homebrew ownership.

`rig doctor` gives actionable configuration and environment findings, a `healthy` or `unhealthy` verdict, and pass/warn/fail/skipped counts. One item means one configuration, XDG directory, history-availability, selected tool/resource/port/skill, retirement or historical-failure check; it is not a subprocess count. Catalogue-only and incompatible selections are skipped, not failures. If configuration cannot load, dependent selection is one skipped group and coverage lists only independently evaluated areas. Manager and deprecation warnings are counted without changing the verdict; actionable findings retain failure status. Healthy means declared setup health, not available package updates, which are explicitly not checked. `rig doctor --verbose` includes runtime paths, configuration sources and model counts. A configuration finding returns 1, while invalid command syntax returns 2.

The `Managers` block lists the built-in managers and custom providers used by the selected tool plan, with available or unavailable executable state, owning catalogue tool or provider identity, and the action to take. JSON carries these lines in the additive `managers` array. A missing provided manager produces one finding on its tool, while consumers name that tool as their blocker. Homebrew requests native installation; other provided managers request a Rig apply. Custom availability establishes that its executable can be found, without invoking it as an availability probe.

Once any catalogue tool declares `provides`, doctor also warns `manager-not-declared:MANAGER` when the selected plan uses a built-in manager with no selected providing tool. Existing configurations without provides receive no such warnings. `rig show TOOL` identifies a manager dependency as derived or declared; an explicit requires duplicate stays silent.

`rig diag` is an offline, share-safe factual summary with the same Tool, Version, Installation, Platform, Architecture, Runtime and Configuration fields as doctor. Platform and architecture describe the runtime host; doctor's selected platform is separate. Installation is `local` for a proven checkout-backed executable, `release` for a Homebrew Cellar payload with its installation receipt, and `unknown` where provenance is unavailable, including a standalone copied release. Version or working directory alone is not provenance. Root or fragment configuration presence is reported without parsing its contents. Use `rig diag --full` to include executable and effective configuration/data/state/cache paths when troubleshooting privately; configuration values and secrets are never printed. `doctor` is the read-only health evaluation.

Neither status nor doctor repairs anything. A catalogue-only tool is neutral, not an installation failure. The JSON state envelope and exit status describe the same result as the text report. Verbose diagnostic metadata includes local paths and must be reviewed before sharing.

Doctor JSON keeps its existing selected-platform envelope and verbose `diagnostics.runtime.platform` fields; the additive `context.platform` describes the runtime host. The verbose human block labels the legacy value Selected platform to avoid conflating the two.

Status and doctor also show selected historical apply failures separately from live observations. A tool can be present now while its last completed apply failed. The historical finding includes the attempt's completion time, age and native exit status; it is not proof that the current declaration will fail again. Same-provider declaration edits retain that caveat. Use the native diagnostic output from the original attempt to investigate, review `rig apply --target ID --dry-run`, and retry deliberately when appropriate. A later successful apply clears that target's visible failure; applying an unrelated target does not. `--problems` retains these findings and JSON carries them in `apply_failures`, separate from native state counts.

History is local per-platform evidence beneath Rig's state directory, not configuration or a package database. Read-only commands never clear or repair it. Missing history is neutral; damaged, inaccessible or unsafe history is an unavailable-history finding. Future completion times are reported as clock discrepancies. If an apply cannot save history, Rig warns separately without changing the provider's actual result. Successful ordering records remain internal; neither success nor failure history retains arguments, locators or provider output.

If you intentionally run without `HOME`, set `RIG_STATE_HOME` or `XDG_STATE_HOME` explicitly as well as any configuration/data overrides. An unresolved state location is unavailable evidence, not proof that no history exists.

`rig status --retired` adds private, read-only evidence for separately declared retired applications. It does not change health counts or cause cleanup, installation or removal. The section is configuration-wide even with `--profile` or `--problems`, and does not appear without the flag. See [Review a retired application's traces](retired-applications.md) for declarations, ownership caveats and partial usage evidence.

## Make the machine follow intent

Preview with `rig apply --dry-run`, then use `rig apply` when the plan is right. It handles supported declared manager prerequisites and reconciles tools, skills and resources in dependency order. Homebrew itself must already be available when required; this is not an arbitrary empty-machine installer.

Repeat `--target ID` for exact entries or use `--scope` to restrict kinds. Selected dependencies remain explicit; Rig does not install an unrelated manager merely because it appears elsewhere in the catalogue. Complete preflight happens before mutation. A local resource problem can fail that row while independent work proceeds.

A live apply, a live upgrade and a confirmed `rig remove --apply` share one lock per platform, so none starts while another runs; the later one refuses at once with the owner's details instead of waiting. Dry runs, removal previews and read-only commands never take it. `rig doctor` warns about a lock whose owner is still running and fails on a stale or unknown one, printing the exact command to remove it once nothing else is running.

Apply does not remove unknown software or silently perform provider housekeeping. Receipt-backed resource retirement concerns declarations removed from the catalogue, not items merely omitted by a profile. A retire-pending service, scheduled job or firewall restriction can also be named with `--target KIND:ID` to retire only that one resource; `rig doctor` prints the exact command. See [Apply and retire resources](operational-resources.md#apply-and-retire-resources).

## Upgrade declared software

`rig upgrade` advances selected software and skills through supported native providers. It does not execute a Brewfile or upgrade an undeclared package list. Native dependency resolution still belongs to the package manager.

A running `launchd` service that names a tool through its subject `tool` is restarted after an upgrade when that tool is an installed Homebrew formula newer than the service's process, so a daemon never keeps running an older version than the one installed. `rig doctor` reports the same condition as a `stale` resource finding with action `run-rig-upgrade`, and stays read-only; the next `rig upgrade`, including the unattended one, repairs it. Declare the link with `tool = "NAME"` in the service table.

Preview with `--dry-run`. Unavailable managers and independent failures are reported per target rather than hiding the rest of the run. A row reads `completed` only when something changed: Rig compares what uv, mise, npm or the Skills CLI records for the target before and after the native command, reports an unchanged target as `skipped` with `current`, and one the manager does not have as `failed` with `not-installed`, even when the native command exits 0. `--unattended` supplies EOF on provider stdin, sets Homebrew's noninteractive flag and records the outcome in `last-upgrade`; selected App Store upgrades are excluded before invocation. It cannot prevent native terminal or graphical authentication. See [Upgrade without watching](unattended-updates.md).

Run cache cleanup, service restarts, logs and other imperative operations with the owning native tool. Rig has no generic `run` or catch-all `maintain` command.

## Make selected intent follow the machine

`rig capture` discovers supported Homebrew inventory without changing it. Capture currently supports Homebrew formulae installed on request and installed casks, not settings, arbitrary applications or every provider.

Select an installed identity and supply an existing category plus your own purpose and rationale:

```sh
rig capture formula:jq --category development \
  --purpose "Query JSON" --rationale "Small composable data queries" --dry-run
rig capture formula:jq --category development \
  --purpose "Query JSON" --rationale "Small composable data queries" \
  --output ./jq-proposal.toml
```

Bare capture or missing metadata produces discovery rather than invented intent. Complete proposals are additive TOML on stdout or in a newly created review file outside active Rig configuration. Review the proposal, then deliberately copy its declarations into your configuration. Capture never overwrites an existing file, removes absent declarations, or duplicates an identity already declared elsewhere in the catalogue. Use a kind-qualified identity when formula and cask names collide.

Proposal generation requires item-owned profile membership. Legacy central membership configurations may use discovery, then migrate membership or adopt manually; Rig rejects an incompatible mixed-mode proposal.

## Export and shell utilities

`rig export --profile NAME --output DIRECTORY` generates a public projection without providers, network access or deployment. The selected profile must be a non-appliable view. `--title` and `--base-url` describe the publication, not private machine intent. See [Export a public rig](exporting.md).

`rig help`, `rig --help` and `rig --version` describe the executable. `rig completion bash|zsh` emits shell registration; Rig does not edit shell startup files.

## Reports, progress and exit status

Text reports and JSON belong on stdout; progress, provider diagnostics and the final outcome belong on stderr. Apply and upgrade buffer completed reports until native work finishes so diagnostics do not split a table. Capture emits reviewable TOML rather than a JSON report.

Status 0 means success or a healthy observation; 1 means operational findings or failed work; 2 means rejected syntax, configuration or selection. Signals return 129, 130 or 143. With `RIG_OUTCOME=auto`, terminal stderr receives a final outcome line; `always` includes redirected stderr and `never` suppresses it. Help, completion and version carry no outcome.

`RIG_PROGRESS=auto` uses a two-line bottom footer on supported interactive terminals for Rig-owned phases and single native-capable items. It shows the command, resolved selection (or selection pending), phase, completed/total work, current target and phase-local outcome counts. These are task counts, not an estimate of elapsed time. Multi-item native phases show compact handoff headers with the target, scope, ordinal and completed count. They omit routine per-item success lines and keep skips, failures and a final phase summary, without reserving footer rows. Rig releases the terminal and emits a durable task header before invoking a native tool, so its prompts, progress display and diagnostics remain unmodified; a separating newline protects output that did not end with one before Rig resumes reporting. Native output can scroll the handoff header away; Rig does not keep a footer over it. Because native streams stay opaque, the separator can leave a blank line after newline-terminated output or a silent item, including a skip.

Completed, failure-free footer phases leave no permanent success summary, including phases with skipped work. The four configuration phases share one footer instead of leaving a growing gap between each phase. Failures, interruption, incomplete work and phases with failed items still leave durable summaries. This does not remove native diagnostic separators or the final command outcome.

Redirected stderr, unsupported or dumb terminals, unavailable geometry and terminals smaller than eight rows or sixty columns receive line events and their phase summaries. Resize is handled at the next safe rendering boundary, never by redrawing over a native tool. If resizing has moved or reflowed the old footer, Rig leaves that text in scrollback rather than risking erasing diagnostics at uncertain coordinates. `lines` explicitly requests line events, `always` also enables declaration-query progress, and `never` suppresses Rig-authored progress. These controls do not change stdout or exit status. Rig uses neither a full-screen interface nor a terminal multiplexer, and restores terminal scrolling on completion, failure and handled interruption; an uncatchable kill cannot guarantee terminal cleanup.

Unknown commands print an error and current usage. For an existing setup, [review configuration and automation](migrating-command-surface.md) before applying changes.

## Applications that update themselves

For a macOS Homebrew cask or App Store application, put `updates = "self"` beside its `install.*` fields and declare its `.app` artifact. The same field is available as `variant.ID.updates` beside variant installation fields. Rig uses healthy artifact presence, installs only an absent app and reports a visible skip on upgrade. Damaged bundles remain findings and are left for manual review. Native pinned tools and formulae keep their own version handling.

For a cask with an application artifact and no explicit policy, Rig reads Homebrew's `auto_updates` metadata through macOS `plutil`, from a local cask tap or Homebrew's cached API definition, without refreshing Homebrew. A cask that does not declare `auto_updates` is managed, as Homebrew treats it. Invalid metadata, or a cask whose definition Homebrew cannot resolve, is an unavailable finding. Set `updates = "managed"` to override that default and avoid the metadata lookup; set `"self"` to make the choice explicit. This does not change the application's own update settings.

When the app is present but its manager does not record it, doctor shows an App Store receipt, residual Homebrew Caskroom evidence or an unclassified source. Absence of a receipt does not prove a hand install. This source detail is information for a self-updating app and a finding for a managed one. A managed mismatch is skipped by apply and upgrade rather than sent to an installer that may refuse. To change its source, quit the app, review removal of its existing copy using the owning system, run `rig apply` and sign in again if needed. App Management restrictions may require an administrator's intervention; Rig never removes or adopts the bundle and never deletes application data.

## Explicit software removal

Declare unwanted software separately from retained catalogue tools:

```toml
[remove.obsolete]
name = "Obsolete application"
provider = "homebrew"
kind = "cask"
locator = "obsolete"
platforms = ["macos"]
profiles = ["default"]
```

`rig remove --dry-run` previews selected declarations; plain `rig remove` does the same. `rig remove --target obsolete --apply` displays the exact preview and requires typing `remove` before native uninstall. It rechecks presence, skips absent items and refuses uncertain observations. A removal identity cannot still be declared by any retained tool installation. Provider arguments are forbidden for removals. No confirmation bypass exists.

Supported native removals are Homebrew formula and cask, mas app, uv tool, npm global and mise tool. App Store removal needs an already authorised sudo grant; Rig uses `sudo -n` and never prompts for one. Native managers own uninstall behaviour. Rig adds no force, zap or retained-data cleanup. Apply, upgrade, deselection and retired-application traces never authorise software removal.

Doctor reports selected removals still present as findings. `rig doctor --unmanaged` additionally reports undeclared-anywhere inventory as information; it neither fails health for undeclared items nor treats profile exclusion as removal authority. Existing declared drift and source mismatches keep their own findings. Removal declarations remain private.

## An attended administrator session

Use `rig apply --sudo` when selected native work may need administrator rights. This explicit option is the privilege hint; Rig does not guess from a cask or request a grant during ordinary apply. Scoped empty plans and healthy self-updating applications need no session. `--dry-run --sudo` only explains the preview and does not authenticate.

For actual work, terminal stdin is required. Before the first task and its progress footer, native sudo validates once and checks that the grant is reusable. Enter any requested password directly into sudo; Rig never reads, stores or supplies it. The owned loop refreshes noninteractively every 30 seconds while the run lasts; `RIG_SUDO_REFRESH_SECONDS` accepts 1–60 seconds when a shorter interval is needed. Run completion, refusal, failure and catchable interruption stop the keeper and its sleep child. Cleanup leaves the native timestamp to expire normally and never runs `sudo -k`.

Refusal or an unusable grant stops before tasks. Lost refresh stops subsequent dispatch after the current native operation returns; Rig does not forcibly terminate an installer. This uses native terminal timestamps and honours native sudo policy. Revocation, custom timestamp rules, App Store sign-in, other authentication and macOS graphical consent remain native decisions; the option cannot bypass them. Unattended upgrade retains its existing contract and does not accept `--sudo`.

## Declared firewall restrictions

[Restrict a listener to the tailnet](operational-resources.md#restrict-a-listener-to-the-tailnet) with a `[firewall.ID]` declaration. `rig show firewall:ID` lists its ports, allowed sources, pf anchor or nftables table, files and observed state. Status and doctor observe without administrator rights and report kernel rules as unverified. `rig apply --dry-run` prints the rendered rules, files and commands. Only `rig apply --sudo` changes a firewall; without it, a firewall that needs work is skipped with `administrator-grant-required`. A present firewall needs no prompt.

## Declared default applications

[Declare default applications](default-applications.md) to map a UTI, extension or URL scheme to a catalogue application's bundle identifier. `rig show default-application:notes` explains private intent offline. Doctor/status verify the installed app identity and report handler drift without changing it. `rig apply --dry-run` describes the resource; `rig apply --target default-application:notes` installs any missing declared owner prerequisite before native assignment. Apply verifies the effective handler after the native setter; failure or pending macOS confirmation keeps the run incomplete. Linux reports unsupported state. Export and deselection never publish or reset handler choices.
