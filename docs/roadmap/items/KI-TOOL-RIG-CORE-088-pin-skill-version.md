---
ki-id: KI-TOOL-RIG-CORE-088
ki-area: CORE
title: Pin skill versions
ki-kind: deliver
ki-purpose: capability
ki-project: rig-hardening
ki-component: orchestration
ki-priority: medium
ki-size: m
ki-assignee: owner
ki-horizon: now
ki-status: awaiting-review
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: 4e97b4b66bf49a34055201b581e8a5584ad3e275
ki-created-at: 2026-12-02T06:30:00Z
ki-updated-at: 2026-12-03T09:22:03Z
---

# KI-TOOL-RIG-CORE-088: Pin skill versions

## Goal

A `skills-cli` skill declaration can name the version it wants. `rig apply` installs that version, observation compares against it without reporting drift, and `rig doctor` and the queries report the pinned version cleanly, so a pinned skill is not reinstalled on every apply.

## Context

On `sol`, Archify was declared for a time with `source = "tt-a1i/archify@v3.2.0"`. The skills CLI installed that tag but recorded the skill's source as `tt-a1i/archify`, without the `@tag`. Rig compares the recorded source with the declared one as plain strings, so it reported the skill as `drifted` (`source-mismatch`) and reinstalled it on every `rig apply`. Rig's skill format has no version field, and the validator rejects unknown fields, so there is no other way to declare a pin today.

How Rig handles skills today, at source revision `7024356`:

- Declaration and validation: `rig_validate_skill` (`src/rig/10-configuration.bash:2048`) requires `name`, `purpose`, `rationale`, `authority`, `source` and `trust`, with optional `source-skill`; the accepted skill fields are listed at `src/rig/10-configuration.bash:277-278`, `:317` and `:406-407` ([RIG-CONF-024](../../specs/configuration.md#rig-conf-024--user-level-skill-declarations)).
- Observation: `rig_skills_cli_load_inventory` (`src/rig/22-observation.bash:559`) reads `skills list --global --json`, and the `skills-cli` branch compares `observed_source` with the declared `source` exactly (`src/rig/22-observation.bash:682`) ([RIG-STATE-027](../../specs/state.md#rig-state-027--user-level-skill-expected-versus-observed-state)).
- Install and upgrade: the skill lifecycle path in `src/rig/40-publication-lifecycle.bash:490-497` and the authority lifecycle in [RIG-ORCH-032](../../specs/orchestration.md#rig-orch-032--user-level-skill-authority-lifecycle).

No skill needs pinning now: Archify stays on its latest version, declared as `source = "tt-a1i/archify"` in chezmoi's `dot_config/rig/conf.d/private_60-skills.toml`.

## Boundary

- **In:** a declared skill version for the `skills-cli` authority, as a field or as the `@tag` on `source`, whichever fits Rig's format best (decide in planning); install of that version; observation that compares the source without its tag and, where the skills CLI exposes it, the installed version, so a pinned skill at its pin is `present`; a distinct finding when the installed version differs from the pin, with reinstall as its action; `rig upgrade` leaving a pinned skill at its pin; doctor and query disclosure of the pin; specification updates, Bats tests with a fake `skills` executable, and the user guide.
- **In, to decide in planning:** how Rig learns the installed version when the skills CLI records only the source without its tag (for example from the installed skill's files or a lock the CLI keeps), and what Rig reports when it cannot tell.
- **Out:** pinning any live skill on `sol` or `terra`; the `ki`, `local`, `runtime` and `plugin` authorities unless planning finds the same shape fits at no cost; chezmoi changes, which Kris sees as a `chezmoi diff` before anything is applied.

## Plan decisions

- **A `version` field, not an `@tag` on `source`.** The skills CLI reads `owner/repo@X` as a version pin only when `X` looks like a semantic version or a full commit, and as a skill filter otherwise, so `@main` or `@release-2026` would silently select a skill named `main`; the CLI also records the source without the suffix. A separate `version` keeps `source` byte-for-byte what the CLI records, leaves the exact source compare, unmanaged inventory and public export untouched, and sits beside Rig's existing `install.version` for tools. `version` is accepted only with `authority = "skills-cli"`, and only as a ref that does not move: the CLI's own version shape (`isVersionPin`: optional `v`, two or more dot-separated numbers, optional `-prerelease` and `+build`) or a full 40-character commit (`isCommitSha`). A branch is refused with a message naming both forms (review follow-up, 2 December 2026). Superseded in part by Kris's decision of 2 December 2026 (next item): the source may carry the pin too.
- **A source suffix is parsed, not refused (Kris, 2 December 2026).** `owner/repo@v1.2` is the usual way to write a version, so a `skills-cli` source may carry the pin as `owner/repo@VERSION` or `#VERSION`. Rig splits the suffix off; the plain source is what install, observation, doctor, `rig show`, upgrade and the comparison with the CLI's record use, and the suffix is the effective version. The `version` field stays; when both are declared they must agree. The suffix obeys the same release-version or full-commit rule. An `@X` whose `X` is not version-shaped is what the Skills CLI reads as a skill filter, so Rig refuses it rather than guessing, and the message says `version` takes a release or commit and `source-skill` picks a skill; a `#ref@skill` fragment and an `@` suffix on a source with a subpath are refused the same way. Public export never carried the install source, only `public-source`, so it is unchanged.
- **Install passes the CLI's own ref form.** Apply runs `skills add <source>#<version> --global --skill <name> ...`, the form the CLI itself writes when it reinstalls a locked skill (`formatSourceInput`), which accepts any ref.
- **The installed version comes from the CLI's global lock.** Read-only inspection of skills 1.9.1 on `sol`: `skills list --global --json` reports `name`, `path`, `agents`, `source`, `sourceUrl`, `sourceType`, `renamedFrom` and `status`, and no ref or version. The CLI's global lock, `$XDG_STATE_HOME/skills/.skill-lock.json` when `XDG_STATE_HOME` is set and `~/.agents/.skill-lock.json` otherwise (`getSkillLockPath`), is a JSON object with `"version": 3` and a `skills` map whose entries carry `source`, `sourceType`, `sourceUrl`, `ref` (written only when the install named one), `commit`, `skillPath`, `skillFolderHash`, `installedAt` and `updatedAt`. Rig reads that file with the same path rule, bounded and without invoking anything, and compares the entry's `ref` with the declared `version` exactly. The skill's own files are not used: their version metadata, such as Archify's `skill-release.json`, is skill-specific.
- **When Rig cannot tell.** A pinned skill whose lock is absent, unreadable, larger than 1 MiB, malformed, older than lock version 3, or without an entry for the skill observes `unavailable` with `pin-unverifiable:<reason>`; doctor's action is `inspect-native-authority`. Apply reinstalls the pin in that case, which is idempotent. An unpinned skill keeps today's observation when the lock is unreadable.
- **Findings.** A pinned skill at its pin is `present` with `verified-pin:<version>`. A pinned skill installed at another ref or none is `drifted` with `version-mismatch:installed=<ref or ->`. An unpinned skill whose lock still records a ref, as after a pin is removed, is `drifted` with the same detail, because `skills update` keeps fetching a recorded ref. Doctor gives both `reinstall-declared-version-with-rig-apply`.
- **Apply observes first.** Today `rig apply` runs `skills add` for every selected `skills-cli` skill whatever its state, so a present skill is reinstalled on every apply, pinned or not, and an unpinned one is quietly advanced, which RIG-ORCH-032 reserves for `rig upgrade`. Apply now observes each `skills-cli` skill and invokes nothing when it is `present`, as the launchd adapter does under KI-TOOL-RIG-CORE-077. Missing, drifted and unavailable skills are installed as before. Dry-run stays unobserved.
- **Upgrade leaves a pin alone.** `rig upgrade` skips a pinned skill with `skipped` and `pinned:<version>`, and runs no `skills update` for it.
- **Disclosure.** `rig show skill:ID` adds a `Version:` line (`-` when unpinned); status, doctor and status JSON carry the pin through the detail above. Public export is unchanged.

## Current state

`rig_validate_skill` has no version field and the field tables reject one. `rig_apply_skill` runs `skills add <source> --global --skill <name>` unconditionally; an isolated probe on the baseline confirmed that an apply with a `present` inventory still invokes `add`. Observation reads only `skills list --global --json`, which carries no ref. `rig upgrade` runs `skills update <name> --global --yes` for every selected `skills-cli` skill. `tests/rig-skills.bats` has a fake `skills` executable that logs argv and serves a JSON inventory file.

## Steps

- [x] Accept `version` on `[skill.ID]` in the field-kind and TOML-type tables; validate it in `rig_validate_skill` (only with `skills-cli`; a release version or full commit SHA, never a branch), and refuse a `skills-cli` source with a `#` fragment or an `owner/repo@suffix`.
- [x] Add a bounded, read-only reader of the skills CLI global lock, using the CLI's path rule, cached once per run, yielding each entry's name and `ref` and a status for absent, oversize, malformed and unsupported locks.
- [x] Compare the lock's `ref` with the declared `version` in `rig_observe_skill` and report `verified-pin`, `version-mismatch` and `pin-unverifiable` as planned; flag a stray ref on an unpinned skill.
- [x] Install `<source>#<version>` in `rig_apply_skill` and skip the native call when the skill observes `present`.
- [x] Skip pinned skills in `rig upgrade` with `pinned:<version>`.
- [x] Give doctor the reinstall action for `version-mismatch`; add `Version:` to `rig show skill:ID`.
- [x] Bats cases with the fake `skills` executable and a fixture lock: validation, pinned install argv, present-at-pin with no reinstall, mismatch, unpinned stray ref, each unverifiable reason, upgrade skip, show and doctor disclosure; keep the existing apply-history fixture passing.
- [x] Update RIG-CONF-024, RIG-STATE-027, RIG-ORCH-032 and RIG-QUERY-008, the skills user guide, `man/rig.1` and the changelog; reassemble `bin/rig`.
- [x] Run the complete gate in [Develop Rig](../../guides/developer/_index.md#verify-the-repository).

## Files touched

- `src/rig/10-configuration.bash`, `src/rig/22-observation.bash`, `src/rig/23-application.bash`, `src/rig/30-commands.bash`, `src/rig/40-publication-lifecycle.bash`, and `src/rig/00-runtime.bash` for the lock cache globals.
- `bin/rig`, regenerated by `scripts/assemble-rig --write`.
- `tests/rig-skills.bats`, and `tests/rig-apply-history.bats` if its strict provider fixture needs the new `list` call declared.
- `docs/specs/configuration.md`, `docs/specs/state.md`, `docs/specs/orchestration.md`, `docs/specs/queries.md`, `docs/guides/user/skills.md`, `man/rig.1`, `CHANGELOG.md`.

## Verify

The complete gate in [Develop Rig](../../guides/developer/_index.md#verify-the-repository) passes: `ki repo audit --repo .`, ShellCheck, `bash -n`, `scripts/assemble-rig --check`, `scripts/benchmark-rig`, `scripts/smoke-native-providers`, `bats tests/ </dev/null`, `mandoc -T lint man/rig.1` and `git diff --check`. Acceptance criteria, each proved by an isolated Bats case:

1. `version = "v3.2.0"`, `3.2`, `3.2.0-rc.1+build.5` or a full commit SHA on a `skills-cli` skill validates; on any other authority, as a branch name, short commit or other non-version value, or beside a `#`/`@` source it fails with a message naming the fix.
2. Apply of a missing pinned skill invokes `add <source>#v3.2.0 --global --skill <name> ...`.
3. With the inventory present and the lock recording `ref: "v3.2.0"`, status reports `present` / `verified-pin:v3.2.0` and apply invokes no `add`.
4. A lock recording another ref or none reports `drifted` / `version-mismatch:installed=...`, doctor names the reinstall action, and apply reinstalls the pin.
5. An unpinned skill whose lock records a ref reports `drifted`; an unpinned skill with no lock keeps `verified-source-and-runtimes`.
6. A pinned skill with an absent, malformed or entry-less lock reports `unavailable` / `pin-unverifiable:<reason>`.
7. `rig upgrade` reports a pinned skill `skipped` / `pinned:v3.2.0` and logs no `update` for it, while an unpinned one is still updated.
8. `rig show skill:ID` prints `Version: v3.2.0`, and `Version: -` when unpinned.

No live `rig apply`, no live skill change, and no read of the real lock from a test.

## Dependencies / blocks

None. The design rests on skills 1.9.1's lock layout, inspected read-only on `sol`; a later CLI that moves the lock or drops `ref` makes a pinned skill `unavailable` rather than wrongly `present`.

## Documentation impact

### Decision Records

None: the field choice and lock reading are recorded in this record's plan decisions and in the specifications; no repository-wide decision changes.

### Specifications

RIG-CONF-024 gains the `version` field and source refusal; RIG-STATE-027 gains the pin comparison, lock source and unverifiable outcome; RIG-ORCH-032 gains pinned install, observe-first apply and the upgrade skip; RIG-QUERY-008 gains the `Version:` disclosure.

### Guides

`docs/guides/user/skills.md` gains a "Pin a skill to a version" section; `man/rig.1` names the field.

### Roadmap

None: the live chezmoi declaration stays unpinned, and any later pin is Kris's change through chezmoi.

## Review

### Delivered

The approved boundary on `main`, from baseline `4e97b4b66bf49a34055201b581e8a5584ad3e275` (the planning commit) to implementation commit `aacef62`, with the review follow-up in `211aa70` and Kris's source-suffix decision in `68a6841`, tagged `v0.9.0`. It is not released: the tag's CI fails at `ki repo audit` until a published `ki` release is pinned. It delivers a `version` field on `skills-cli` skills, pinned install as `source#version`, the installed ref read from the Skills CLI global lock, the three pin findings, observe-first apply, the upgrade skip, the `Version:` disclosure, specifications, guide, manual page and changelog. Excluded as planned: the other authorities, any live skill on `sol` or `terra`, chezmoi, push and release.

### Change Summary

- `src/rig/10-configuration.bash`: `skill:version` accepted; `rig_valid_skill_version` validates the ref, and (after Kris's decision) `rig_skill_pin` parses an `@`/`#` suffix rather than refusing `#ref` and `owner/repo@suffix` sources.
- `src/rig/22-observation.bash`: `rig_skills_cli_lock_path` and `rig_skills_cli_load_lock` read the lock bounded and once per run (Bash 3.2, character-walking parser that reads only the `skills` map); `rig_observe_skill` reports `verified-pin`, `version-mismatch:installed=REF` and `pin-unverifiable:REASON`, and flags a ref left on an unpinned skill; doctor gives `version-mismatch` the action `reinstall-declared-version-with-rig-apply`.
- `src/rig/23-application.bash`: apply observes a `skills-cli` skill first, returns without invoking anything when it is `present`, and appends `#version` to the source.
- `src/rig/40-publication-lifecycle.bash`: upgrade reports a pinned skill `skipped` / `pinned:VERSION`.
- `src/rig/30-commands.bash`: `rig show skill:ID` prints `Version:`.
- `src/rig/00-runtime.bash`, `bin/rig` (reassembled), `tests/rig-skills.bats` (seven new cases), RIG-CONF-024, RIG-STATE-027, RIG-ORCH-032, RIG-QUERY-008, `docs/guides/user/skills.md`, `man/rig.1`, `CHANGELOG.md` (one Capabilities and one Changed bullet, following the file's consolidated Pre-1.0 baseline, which has no Unreleased section).
- No deviation from the plan. `tests/rig-apply-history.bats` needed no change: its strict fixture answers the new `list` call with exit 99, the skill observes `unavailable`, and apply proceeds to `add` as the case expects.

### Verification

Every command in [Develop Rig](../../guides/developer/_index.md#verify-the-repository), run in the worktree after the last edit:

- `ki repo audit --repo .`: PASS=16 WARN=2 FAIL=0; both warnings (`maturity`, `docs/_index.md`) and the roadmap's project-rollout warnings are pre-existing.
- ShellCheck over `bin/rig`, `install.sh`, `src/rig/*.bash` and the scripts: clean. `bash -n` on each: clean. `scripts/assemble-rig --check`: clean.
- `scripts/benchmark-rig`: within budget (show-item 2s, show 2s, show-all 1s, status 3s). `scripts/smoke-native-providers`: pass.
- `bats tests/ </dev/null`: 658 of 658 pass, including the seven new cases covering acceptance criteria 1 to 8. Rerun after the review follow-up below.
- `mandoc -T lint man/rig.1` and `git diff --check`: clean.
- The lock parser was also run read-only under `/bin/bash` 3.2.57 against a scratch copy of the real lock with a `ref` added and a decoy `ref` under `dismissed`: it returned `archify=v3.2.0`, `caveman=` and ignored the decoy, in under 0.1s.

### Outstanding concerns

- The installed-ref source is the Skills CLI's private lock layout (version 3, as written by skills 1.9.1). A future CLI that moves the lock or stops writing `ref` makes pinned skills `unavailable` (never wrongly `present`), and the reader would then need updating.
- Observe-first apply changes behaviour for every `skills-cli` skill, not only pinned ones: an unpinned present skill is no longer re-added, and so no longer quietly advanced, by `rig apply`. This matches RIG-ORCH-032 ("only `rig upgrade` MAY advance"), but it is broader than the record's literal boundary and is for Kris to confirm at review.
- Review follow-up, 2 December 2026: a blind review found that `version` accepted a branch, which would observe as `present` while the branch moved on and which `rig upgrade` would skip. Validation now accepts only the Skills CLI's own version shape or a full commit SHA, and the error names both forms. The lock was checked first for a way to tell a branch from a tag: it records `ref` as typed and the resolved `commit`, but no ref type, and a branch and a tag both resolve to one commit, so the lock cannot tell them apart without a network call; the shape rule was chosen. A tag named like a branch (`release-2026`) is now refused too; its commit SHA pins it instead. On `main` as `211aa70`.
- Scheduled jobs: Rig's launchd plists carry only the declaration's `environment`. Kris's `scheduled-job.rig-update` sets `HOME` and `PATH` but not `XDG_STATE_HOME`, so in that job the Skills CLI and Rig both look for the lock under `~/.agents/`. The live log shows the effect today, unpinned: `skills update` prints "No installed skills found matching: archify" and Rig records the task `completed`. The fix belongs in chezmoi's declaration (proposed in the delivery report, not applied); the skills guide now says a job running `rig` or `skills` needs the shell's `XDG_STATE_HOME`. A Rig follow-up could treat that CLI message as a failed update rather than `completed`; it needs its own record if wanted.
- Kris's decision, 2 December 2026, replaced the source refusal with parsing: a version-shaped `@` or `#` suffix now pins the skill, and only a non-version suffix, one disagreeing with `version`, or an `@` on a subpath source fails to load. Verified by the complete gate, a revised validation case and one new end-to-end Bats case, on `main` as `68a6841`.

### Post-change review

The goal holds: a pinned skill installs at its ref, observes `present` at it, is not reinstalled by apply and is left alone by upgrade, and doctor and `show` disclose the pin. Scope stayed within the plan; the one broadening, observe-first apply for unpinned skills, was decided in planning and is named above. Regression risk is low and covered: unpinned observation is unchanged when the lock is absent, the existing skills, history and isolation suites pass, and the lock is read without invoking anything. Ready for acceptance subject to Kris's view on the two behaviour changes above and on the chezmoi environment fix for scheduled jobs.

### Mini recap

Delivered a `version` field for `skills-cli` skills with lock-based observation, observe-first apply and an upgrade skip, verified by the complete gate (658 Bats cases). Concerns: dependence on the Skills CLI lock layout, and the two deliberate behaviour changes awaiting Kris's confirmation. Learning to route, not promoted: `skills list --json` hides the ref, and the CLI's `owner/repo@X` form means a skill filter unless `X` looks like a version, which is worth a line in the `ki-repo-tools` or Rig developer notes if pins spread to other authorities.

## Discussion

Captured at Kris's request, passed by Kitteth on 1 December 2026 and handed to Ferris (ki.tools) by Hob Sol on 2 December 2026: Rig should be able to pin a skill to a particular version, as a feature in its own right. Kris asked for a record and a build. Once a release is ready, Hob Sol does `sol`'s apply and Hob Terra does `terra`'s. Untriaged: adopt it under `ki-work next` and plan it under `ki-work plan`.

Adopted and planned to Ready on 2 December 2026 by Ferris's background run, on Kris's request for a record and a build as relayed by Ferris; the build proceeds on branch `ferris/skill-version-pin`, and the plan decisions above are open to Kris at review.
