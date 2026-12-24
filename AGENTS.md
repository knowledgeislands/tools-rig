# Working in rig

Rig is one standalone command-line tool. The runtime entry point is `bin/rig`; keep it compatible with Bash 3.2 and do not introduce a runtime dependency beyond Bash.

Use `ki-repo-tools` for shared CLI and delivery policy, `ki-git` for commit and publication authority, and the authoring, guide and specification skills for their document contracts. [Develop Rig](docs/guides/developer/_index.md) owns the complete local verification commands; the [definition of done](docs/guides/developer/definition-of-done.md) and [release guide](docs/guides/developer/releasing.md) add Rig-specific checks and procedures.

## Product boundary

Rig is the declarative description and manager of a person's working setup. Its catalogue owns tool identity, category, purpose, rationale, relationships, and supported platforms; profiles select catalogue subsets; providers materialise them; state compares the selection with provider observations.

Rig's manager-of-managers model belongs beneath that catalogue. It owns package-selection intent, profile resolution, provider selection, dependency ordering, capability checks and outcome reporting. Homebrew, uv, downloads and custom executables retain native resolution, execution semantics, credentials and installation state; Rig does not orchestrate Brewfiles or Homebrew Bundle. ChezMoi retains its native source, templates and application semantics. Imperative operations and provider housekeeping belong to native tools, not a generic Rig runner.

Do not embed a workstation's personal catalogue, package list, profile, publication, or machine-specific path in the executable. Portable behaviour belongs here; a person's choices belong in their Rig configuration. A published rig is a derived public projection, never the authority for private configuration or observed machine state.

## XDG contract

Use `${XDG_CONFIG_HOME:-$HOME/.config}/rig`, `${XDG_DATA_HOME:-$HOME/.local/share}/rig`, `${XDG_STATE_HOME:-$HOME/.local/state}/rig`, and `${XDG_CACHE_HOME:-$HOME/.cache}/rig`. Honour the corresponding `RIG_CONFIG_HOME`, `RIG_DATA_HOME`, `RIG_STATE_HOME`, and `RIG_CACHE_HOME` overrides.

XDG defines no executable directory. `install.sh` therefore defaults to `~/.local/bin` and honours `RIG_INSTALL_DIR`. Manual pages default beneath `${XDG_DATA_HOME:-$HOME/.local/share}/man/man1` and honour `RIG_MAN_INSTALL_DIR`.

## Repository shape

- `src/rig/*.bash` are ordered authored modules; `src/rig/00-runtime.bash` owns the sole authored `RIG_VERSION`, and `scripts/assemble-rig` deterministically generates the committed `bin/rig`.
- `bin/rig` is the single executable installation payload and contains the assembled runtime version; never edit it directly or introduce a runtime module loader.
- `tests/rig.bats` tests the public command contract.

## Authoring notes

`rig_get_value` returns through the single global `RIG_VALUE`, so any helper that calls it clobbers a value the caller has not yet read. Read `RIG_VALUE` into a local before calling anything else.

A bats assertion that opens with `[[` or `!` ends `|| false`, as `ki-repo-tools` sets. Expanding a possibly-empty array under `set -u` needs `"${A[@]+"${A[@]}"}"`.

Run `bats tests/` with stdin redirected from `/dev/null`; without it a test that reads a prompt hangs on the terminal.

Every `setup` calls `rig_test_isolate` from `tests/helpers/isolate.bash` as its first statement. A person's shell exports `XDG_CONFIG_HOME` and `XDG_STATE_HOME`, and the launchd adapter defaults to `/bin/launchctl` in `gui/<uid>`, so an invocation that names no override reconciles the runner's own machine and an apply retires the resources it finds there. The helper removes the inherited base directories, moves `HOME` into the test's tree, and points launchd at an inert stub in a domain no machine owns; an explicit override on a single invocation still wins.

The focused isolation guard in `tests/rig.bats` checks the default state path and destructive adapter overrides. Run the suite with a hostile inherited `XDG_STATE_HOME` when changing the helper; that proves containment survives an ambient state directory rather than only a normal developer shell.

The helper also sets `RIG_PLATFORM=macos` and gives each test a manager-free `PATH` rooted in `/usr/bin:/bin`. A native-provider test either names its own explicit executable or calls `rig_test_provider NAME`, then registers exact argv, exit status, and output with `rig_test_provider_response NAME 'ARGUMENTS' STATUS 'OUTPUT'` (`-` means no output). The fixture logs invocations in `RIG_TEST_PROVIDER_LOG` and fails an undeclared call with exit 99. Use explicit `RIG_PLATFORM=linux` for the second platform branch. `scripts/smoke-native-providers` remains the real-manager integration check; never make `bin/rig` test-aware.

The helper also points the built-in macOS application inventory at an empty test-owned root and stubs `plutil`. A test of application discovery creates `.app` fixtures there and may override `RIG_PLUTIL` for classification cases; no test scans the runner's `/Applications` tree by default.

`defaults`, `dockutil`, and `killall` are the same hazard by a different route, and the helper stubs all three for it. Moving `HOME` does not contain `defaults`: it reaches the user domain through `cfprefsd`, so a run under a sandboxed `HOME` writes the real domain using the sandboxed path as its value, so a screenshot location can end up pointing at a deleted temporary directory. Each stub logs its own argv beside itself, because asserting on an observed value cannot distinguish a contained read from a real one when the runner has never set the key.

## Verification

Run the complete local gate in [Develop Rig](docs/guides/developer/_index.md#verify-the-repository) before committing; keep that guide as the single command list.

Never reproduce a destructive Rig defect by applying against the live workstation, even with every sandbox variable set. Rig manages the machine you are working on, and an apply that escapes its sandbox by one unset variable unloads that machine's running services. A defect that retires, unloads, or deletes is reproduced by a test under `tests/`, or by a throwaway catalogue whose declarations name nothing the machine owns — never by running the failing scenario against the real estate to watch it fail. A sandbox is not proof of containment, since a leak path may exist that was never isolated.

## Working contract

- Develop `tools-rig` only in a linked worktree. Under `ki-git`, fast-forward verified changes into the primary `main` checkout so every session runs committed code.
