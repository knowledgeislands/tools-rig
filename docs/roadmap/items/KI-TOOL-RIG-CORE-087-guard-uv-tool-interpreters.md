---
ki-id: KI-TOOL-RIG-CORE-087
ki-area: CORE
title: Guard uv tool interpreters
ki-project: rig-hardening
ki-priority: medium
ki-size: m
ki-assignee: owner
ki-status: cancelled
ki-resolution: obsolete
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-11-30T22:45:00Z
ki-updated-at: 2026-12-19T12:00:00Z
---

# KI-TOOL-RIG-CORE-087: Guard uv tool interpreters

## Goal

A uv tool that Rig installs keeps working when Homebrew moves to a new Python, and when one does break, `rig doctor` names the broken interpreter and the repair rather than calling the tool missing.

## Context

On `sol`, Homebrew upgraded `python@3.14` to 3.15 and removed 3.14. The uv tool `headroom-ai` (declared as `headroom` with locator `headroom-ai[all]`) had its environment linked to `/opt/homebrew/opt/python@3.14`, so its `python` link and the `~/.local/bin/headroom` launcher failed with "bad interpreter", `uv tool list` warned "Tool headroom-ai environment not found", and Claude Code's SessionStart hook (`headroom init hook ensure`) failed at every session start. `headroom-ai[all]` does not resolve on 3.15, because torch has no cp315 wheels. Kris repaired it on 30 November 2026 with `uv tool install headroom-ai[all] --reinstall --python 3.14 --python-preference only-managed`; its environment now links to a uv-managed CPython 3.14.

At capture, a second declared uv tool, `claude-swap`, is still broken the same way: its `bin/python` links to `/opt/homebrew/opt/python@3.14/bin/python3.14` and its `pyvenv.cfg` names `home = /opt/homebrew/opt/python@3.14/bin`. `rig doctor` reports it as `claude-swap: missing via uv (-); owner=uv; action=run-rig-apply`, because `uv tool list` writes the warning to standard error and leaves the tool out of standard output.

How Rig handles uv tools today, at source revision `598a01deabb8dc2d49424a488abf734c09b17890`:

- Install is `uv tool install` plus any `install.arguments`, then the locator, with no interpreter or preference chosen by Rig (`src/rig/21-provider-state.bash:623-628`, `rig_append_arguments` at `:533-554`; [RIG-ORCH-017](../../specs/orchestration.md#rig-orch-017--built-in-native-command-matrix)).
- Observation runs `uv tool list` and matches the normalised distribution name at the start of a line (`src/rig/21-provider-state.bash:618-622`, `:739-748`, `:1127-1135`), so a tool whose environment is gone is indistinguishable from one never installed.
- Upgrade is `uv tool upgrade NAME` (`src/rig/40-publication-lifecycle.bash:553-556`); [RIG-ORCH-024](../../specs/orchestration.md#rig-orch-024--declaration-scoped-upgrades) forbids provider-wide maintenance, so Rig never runs a Homebrew cleanup that removes a formula it did not name.
- Doctor's provider check is executable availability only (`rig_doctor_native_availability`, `src/rig/22-observation.bash:1658-1669`); tool health comes from the observation above ([RIG-STATE-013](../../specs/state.md#rig-state-013--doctor-health-synthesis)).

## Boundary

- **In:** a doctor finding, owner `uv`, for a selected uv tool whose environment's interpreter is missing, distinct from `missing` and naming the reinstall as its action; a way for Rig to install uv tools against uv-managed Pythons rather than Homebrew's, such as `UV_PYTHON_PREFERENCE=only-managed` in uv's invocation environment or a per-tool interpreter declaration; making `rig apply` repair, not merely re-request, a tool in that state; specification, Bats tests with a fake `uv`, and the user guide.
- **In, to decide in planning:** whether managed-only becomes the default for every uv tool or an opt-in per tool or provider, and whether a tool may pin a Python version, as `headroom` needs 3.14 until torch ships cp315 wheels; whether `rig upgrade` should also check, before a Homebrew Python formula upgrade it drives, that no uv tool still links to it. Rig does not drive the removal seen here, and managed interpreters would make the check redundant, so it is likely out.
- **Out:** repairing `claude-swap` or any live tool on `sol` or `terra` during delivery; restarting services after an upgrade, which is KI-TOOL-RIG-CORE-075; managing Homebrew's own cleanup or autoremove.

## Cancelled

Closed on 19 December 2026 by Ferris as already delivered: Hob Terra recorded it done on main on 13 December 2026 (BREW-DAILY a) and the CHANGELOG carries it: uv tools install with `--python-preference only-managed` by default, a declaration may pin a Python or opt out, `rig doctor` reports a missing interpreter as `drifted (interpreter-missing)` and `rig apply` and `rig upgrade` reinstall it. It was never worked through a pulled record or a review packet, so nothing here is an acceptance by Kris; he can reopen it. Outstanding: none; the upgrade-time Homebrew Python guard stays out, as the record decided.

## Discussion

**Related records.** KI-TOOL-RIG-CORE-075 is related through the same `headroom` tool but independent: it keeps a running service on the upgraded version, while this record keeps the tool's interpreter in place.

Captured at Kris's request from Lupin (personal.summit), sent through Kitteth to Ferris (ki.tools) on 30 November 2026. It is a new record rather than an addition to KI-TOOL-RIG-CORE-075, whose scope is restarting a stale service process after `rig upgrade` advances its tool; a broken interpreter after a Homebrew change is a different failure, found by a different check, with a different fix. The three suggestions from the incident (doctor detection, managed Pythons, an upgrade guard) are one record because detection and prevention share the uv observation path and the guard is likely out. Untriaged: adopt it under `ki-work next` and plan it under `ki-work plan`.

_13 December 2026, Hob Terra (BREW-DAILY a):_ `rig upgrade` now reinstalls a declared uv tool whose interpreter has gone, with its declared arguments. The doctor finding and the managed-Python choice remain open.

_13 December 2026, Hob Terra (BREW-DAILY a):_ Done on main. `rig doctor` reports a selected uv tool whose environment directory exists without its interpreter as `drifted (interpreter-missing)`, owner `uv`, action `reinstall-with-rig-apply`; `rig apply` and `rig upgrade` reinstall it. uv tools install with `--python-preference only-managed` by default; a declaration pins a version with `install.arguments = ["--python", "3.14"]` and opts out with its own `--python-preference`, `--managed-python` or `--no-managed-python`. The upgrade-time Homebrew Python guard stays out, as the managed default makes it redundant. Status left at triage for the owner to accept.
