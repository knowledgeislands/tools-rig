# Runtime portability — RIG-PORT

This area of the [Rig Specifications](_index.md) defines the installed runtime and persistent-path contract. It follows [ADR-KI-TOOL-RIG-001](../decisions/ADR-KI-TOOL-RIG-001-shell-only-runtime.md) and [ADR-KI-TOOL-RIG-002](../decisions/ADR-KI-TOOL-RIG-002-xdg-directory-contract.md).

## Runtime

### RIG-PORT-001 — Shell-only core

The installed Rig executable MUST require only Bash 3.2 or later for its command parsing, configuration loading, catalogue and profile resolution, built-in provider adapters, extension dispatch, state comparison, and public-data export. Built-in launchd and macOS workstation behaviour MUST NOT introduce a Bun, Node.js, Python, or other runtime dependency.

_Conformance:_ conforming

_Verify:_ ShellCheck validates the Bash executable and Bats runs core, launchd, settings, Dock, and inventory commands without another language runtime on `PATH`.

_Evidence:_ `bin/rig` implements parsing, resolution, built-in adapters, state, and export in Bash; ShellCheck plus `built-in launchd observes applies and retires declared resources` and the four `tests/rig-macos.bats` tests exercise those native surfaces without another language runtime.

### RIG-PORT-002 — XDG application directories

Rig MUST place configuration, data, state, and cache beneath the corresponding XDG Base Directory roots unless a complete Rig application-directory override is set.

_Conformance:_ conforming

_Verify:_ `bats tests/rig.bats` invokes `rig doctor --verbose` with isolated XDG and Rig-specific environment values.

_Evidence:_ `tests/rig.bats` covers XDG-derived paths and the precedence of `RIG_CONFIG_HOME`, `RIG_DATA_HOME`, `RIG_STATE_HOME`, and `RIG_CACHE_HOME`.

### RIG-PORT-003 — Conventional executable location

The release installer MUST default to `~/.local/bin` and MUST allow `RIG_INSTALL_DIR` to replace that destination.

_Conformance:_ conforming

_Verify:_ Bats installer tests link into isolated default and overridden destinations.

_Evidence:_ `install.sh` implements the destination contract and `tests/rig.bats` verifies overridden executable and manual destinations.

### RIG-PORT-004 — Verbose doctor diagnostics

`rig doctor --verbose` MUST include the runtime version, invoked executable, Bash version, platform, effective XDG paths, configuration sources and validity, and available model counts. Diagnostic metadata collection MUST NOT itself invoke a provider; doctor MAY perform its ordinary read-only observations. Missing or invalid configuration MUST remain diagnosable and produce health findings rather than prevent independent checks. Invalid syntax MUST return 2.

_Conformance:_ conforming

_Verify:_ Run isolated Bats tests for valid, invalid, unavailable and dry-run cases.

_Evidence:_ `rig_command_doctor`, diagnostic helpers and `tests/rig-doctor-config.bats` plus public CLI fixtures cover paths, validity, JSON and observation.

### RIG-PORT-005 — Doctor XDG accessibility

`rig doctor` MUST inspect the effective configuration, data, state, and cache application paths without creating or changing them. An existing non-directory or inaccessible path, or an absent path without an accessible writable ancestor, MUST be a configuration-owned health finding.

_Conformance:_ conforming

_Verify:_ Bats supplies a regular file as an effective Rig data directory and asserts a deterministic status-1 XDG finding while provider mutation remains absent.

_Evidence:_ `rig_doctor_path_finding` performs read-only path checks and the doctor XDG Bats case covers the non-directory boundary.

### RIG-PORT-006 — Exact release selection

The release installer MUST accept an optional positional version in exact `vX.Y.Z` form. The positional version MUST take precedence over the `RIG_VERSION` compatibility environment variable, which MUST accept the same exact form. With neither input, the installer MUST discover the latest GitHub release and MUST NOT fall back to a mutable branch. Invalid positional or environment versions MUST return status 2 before network access or destination mutation. A discovered tag that is absent or not an exact version MUST fail before artifact download. A valid release installation MUST continue to stage and validate both executable and manual before replacing either destination.

_Conformance:_ conforming

_Verify:_ Bats installer fixtures cover positional precedence, environment compatibility, latest-release discovery, invalid-input non-execution, immutable artifact URLs, and staged validation.

_Evidence:_ `install.sh` implements the exact-version contract and `tests/rig.bats` exercises isolated network fixtures and destinations.

### RIG-PORT-007 — Public interface alignment

The shipped command inventory and each command synopsis MUST agree across top-level and command-local help, README, consumer command guide, `rig(1)`, Bash and Zsh completion output, and the current changelog baseline. User and developer guides, Specifications, and Decision Records MUST describe affected configuration, lifecycle, built-in-provider, extension, and trust-boundary behaviour consistently. The release procedure MUST include an explicit pre-release alignment check.

_Conformance:_ conforming

_Verify:_ Bats checks the shipped command inventory across README, consumer command guide, changelog, manual, and generated completions; compares human-facing synopsis; and exercises command-local help plus targeted manual structure. Repository guide, specification, and decision audits verify documentation structure.

_Evidence:_ `help describes the current command surface`, `public command inventory stays aligned across documentation`, `completion help provide command-local help`, and `completion definitions evaluate and expose accepted options` in `tests/rig.bats` enforce the shipped interface alignment.

### RIG-PORT-008 — Optional skill-authority executables

Rig core MUST remain Bash 3.2-compatible and dependency-free. Skill-authority executables MUST be optional native integrations discovered only for observation or explicit mutation; their absence MUST produce a bounded unavailable result rather than prevent declaration queries. Tests MUST isolate fake homes and executables and MUST NOT read or modify real user skill roots.

_Conformance:_ conforming

_Verify:_ ShellCheck and Bash syntax gates cover the runtime; isolated Bats tests exercise absent executables and temporary runtime roots.

_Evidence:_ `bin/rig` implements skill parsing and state in Bash; `tests/rig-skills.bats` supplies fake HOME, configuration, Skills CLI, KI, and runtime roots.

### RIG-PORT-009 — Deterministic authored assembly

Between immutable releases, `RIG_VERSION` MUST carry a development marker that distinguishes the checkout from the latest tag without selecting the next release number. Release verification MUST reject non-final tags and check an exact final `vX.Y.Z` tag against the assembled runtime version. Bats release-surface assertions MUST cover development-versus-release documentation, while `.github/workflows/ci.yml` provides final-tag evidence.

Rig's authored Bash modules MUST assemble byte-for-byte into the committed `bin/rig`. `src/rig/00-runtime.bash` MUST own the sole authored `RIG_VERSION`, assembly MUST copy it into the single installed executable, and release verification MUST check the assembled runtime version. Every authored module and assembled output MUST parse under macOS Bash 3.2 and pass ShellCheck without introducing a runtime module loader.

_Conformance:_ conforming

_Verify:_ Run `scripts/assemble-rig --check`, Bash 3.2 syntax checks, and ShellCheck over `src/rig/*.bash` and `bin/rig`.

_Evidence:_ `scripts/assemble-rig` concatenates the ordered `src/rig/` modules and detects drift; repository verification covers the source modules and committed payload.

### RIG-PORT-010 — Representative query performance

On the documented reference macOS machine, `rig show tool-001`, `rig show`, and `rig show --all` SHOULD each complete the deterministic 100-tool, 1,434-line benchmark in no more than two seconds. Automated verification MUST apply an overrideable five-second portable query guard and eight-second fake-provider observation guard so shared or contended runners do not turn the measured macOS target into a flaky correctness test.

_Conformance:_ conforming

_Verify:_ Run `RIG_BENCHMARK_BUDGET_SECONDS=2 scripts/benchmark-rig` on the reference machine and the default portable budget in Bats.

_Evidence:_ `tests/helpers/large-catalogue-fixture.bash`, `scripts/benchmark-rig`, and `tests/rig-performance.bats` provide the deterministic fixture, measured target, and portable regression guard.

### RIG-PORT-011 — Bounded native smoke

Development verification MUST probe available native managers only through read-only version operations in a disposable HOME and XDG environment. An absent optional manager MUST report an explicit skip, while a failed probe for an available manager MUST fail the smoke check. Native smoke MUST complement rather than replace deterministic fake-based provider behaviour tests.

_Conformance:_ conforming

_Verify:_ Run `scripts/smoke-native-providers` with available and unavailable native-manager commands and inspect its outcome classifications.

_Evidence:_ `scripts/smoke-native-providers` bounds Homebrew, uv, mise, npm, chezmoi, and mas probes to disposable-environment version calls; the complete Bats suite retains fake-based command and state assertions.

### RIG-PORT-012 — Continuous verification contract

Automated verification MUST run the Bats suite on both a current GNU/Linux environment and macOS under `PATH=/usr/bin:/bin:/usr/sbin:/sbin` with the system Bash, and both runners MUST install the same pinned `bats-core`. The Linux run asserts that Rig's portable core behaves the same away from macOS; the macOS run asserts that Rig requires nothing beyond the tools macOS ships, so nothing MAY be added to that PATH to satisfy a test. Every suite assertion written as a compound command MUST fail the test when it is false, because Bash 3.2 does not apply `set -e` to one. A case that cannot be asserted on a platform MUST skip with a stated reason rather than fail or be removed, and test infrastructure MAY name its own interpreter through `RIG_TEST_PYTHON` without relaxing the restricted PATH. Release verification MUST depend on lint, test and manual verification so that a tag cannot pass over a red gate. Timing MUST NOT be asserted on a shared runner.

_Conformance:_ conforming

_Verify:_ Run `bats --print-output-on-failure tests/`, then the same suite under `PATH=/usr/bin:/bin:/usr/sbin:/sbin` with `/bin/bash`, and inspect a complete run of `.github/workflows/ci.yml` for a stated reason on every skip.

_Evidence:_ `.github/workflows/ci.yml` pins the harness, aligns the lint job with the local gate and gates `release-tag` behind it; `tests/helpers/toml-parser.bash` supplies the interpreter probe and its stated skip.

### RIG-PORT-013 — Distinct support commands

`rig help [COMMAND]` MUST show general or command-specific usage, and `rig diag` MUST report offline facts without exposing local configuration paths by default. `rig diag --full` MAY include the local configuration path for private troubleshooting. `rig doctor` MUST remain a separate read-only health evaluation whose findings affect its exit status.

_Conformance:_ conforming

_Verify:_ Isolated command tests exercise general and nested help, share-safe and full diagnostics, and doctor findings without provider mutation.

_Evidence:_ `rig_command_diag`, `main`, and `tests/rig.bats` cover the root routes and diagnostic disclosure boundary; doctor findings are covered in `tests/rig-doctor-config.bats`.

### RIG-PORT-014 — Command-line option grammar

Every Rig command MUST read its options through one grammar derived from the authored option inventory. A long option that takes a value MUST accept it as the next word or after `=`, keeping the text after `=` literally, and the word after a value option MUST be taken as its value even when it begins with `-`. `--json` MUST be equivalent to `--format json` on every command that offers `--format`, and `--format text|json` MUST remain accepted. `-n` MUST be equivalent to `--dry-run` on every command that offers `--dry-run`. `--` MUST end option processing so that every later word is an operand; a command without operands MUST accept only a trailing `--`. A flag given a value, an unknown option, a repeated option, including `--json` with `--format`, and any word after `--` on a command without operands MUST exit 2 with the command's usage.

_Conformance:_ conforming

_Verify:_ Isolated Bats cases compare equals and separate value forms, `--json` and `--format json`, and `-n` and `--dry-run` output, exercise `--` with operand and operand-free commands, and assert exit 2 for each violation.

_Evidence:_ `rig_command_normalise` in `src/rig/00-runtime.bash` applies the grammar from `rig_command_options` before `main` dispatches; `tests/rig-cli-surface.bats` covers the equals form, the JSON flag, the short dry run, verbatim values, end of options, violations, and the help and completion surfaces.
