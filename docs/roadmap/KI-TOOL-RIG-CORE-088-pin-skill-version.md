---
id: KI-TOOL-RIG-CORE-088
area: CORE
title: Pin a skill to a version
priority: medium
size: m
assignee: owner
status: triage
blocks: []
blocked_by: []
baseline_ref: null
created_at: 2026-12-02T06:30:00Z
updated_at: 2026-12-02T06:30:00Z
---

# KI-TOOL-RIG-CORE-088: Pin a skill to a version

## Goal

A `skills-cli` skill declaration can name the version it wants. `rig apply` installs that version, observation compares against it without reporting drift, and `rig doctor` and the queries report the pinned version cleanly, so a pinned skill is not reinstalled on every apply.

## Context

On `sol`, Archify was declared for a time with `source = "tt-a1i/archify@v3.2.0"`. The skills CLI installed that tag but recorded the skill's source as `tt-a1i/archify`, without the `@tag`. Rig compares the recorded source with the declared one as plain strings, so it reported the skill as `drifted` (`source-mismatch`) and reinstalled it on every `rig apply`. Rig's skill format has no version field, and the validator rejects unknown fields, so there is no other way to declare a pin today.

How Rig handles skills today, at source revision `7024356`:

- Declaration and validation: `rig_validate_skill` (`src/rig/10-configuration.bash:2048`) requires `name`, `purpose`, `rationale`, `authority`, `source` and `trust`, with optional `source-skill`; the accepted skill fields are listed at `src/rig/10-configuration.bash:277-278`, `:317` and `:406-407` ([RIG-CONF-024](../specs/configuration.md#rig-conf-024--user-level-skill-declarations)).
- Observation: `rig_skills_cli_load_inventory` (`src/rig/22-observation.bash:559`) reads `skills list --global --json`, and the `skills-cli` branch compares `observed_source` with the declared `source` exactly (`src/rig/22-observation.bash:682`) ([RIG-STATE-027](../specs/state.md#rig-state-027--user-level-skill-expected-versus-observed-state)).
- Install and upgrade: the skill lifecycle path in `src/rig/40-publication-lifecycle.bash:490-497` and the authority lifecycle in [RIG-ORCH-032](../specs/orchestration.md#rig-orch-032--user-level-skill-authority-lifecycle).

No skill needs pinning now: Archify stays on its latest version, declared as `source = "tt-a1i/archify"` in chezmoi's `dot_config/rig/conf.d/private_60-skills.toml`.

## Boundary

- **In:** a declared skill version for the `skills-cli` authority, as a field or as the `@tag` on `source`, whichever fits Rig's format best (decide in planning); install of that version; observation that compares the source without its tag and, where the skills CLI exposes it, the installed version, so a pinned skill at its pin is `present`; a distinct finding when the installed version differs from the pin, with reinstall as its action; `rig upgrade` leaving a pinned skill at its pin; doctor and query disclosure of the pin; specification updates, Bats tests with a fake `skills` executable, and the user guide.
- **In, to decide in planning:** how Rig learns the installed version when the skills CLI records only the source without its tag (for example from the installed skill's files or a lock the CLI keeps), and what Rig reports when it cannot tell.
- **Out:** pinning any live skill on `sol` or `terra`; the `ki`, `local`, `runtime` and `plugin` authorities unless planning finds the same shape fits at no cost; chezmoi changes, which Kris sees as a `chezmoi diff` before anything is applied.

## Dependencies / blocks

None.

## Discussion

Captured at Kris's request, passed by Kitteth on 1 December 2026 and handed to Ferris (ki.tools) by Hob Sol on 2 December 2026: Rig should be able to pin a skill to a particular version, as a feature in its own right. Kris asked for a record and a build. Once a release is ready, Hob Sol does `sol`'s apply and Hob Terra does `terra`'s. Untriaged: adopt it under `ki-work next` and plan it under `ki-work plan`.
