---
ki-id: KI-TOOL-RIG-CLI-028
ki-area: CLI
title: Commands report the truth
ki-project: rig-hardening
ki-priority: medium
ki-size: l
ki-assignee: owner
ki-status: cancelled
ki-resolution: rejected
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-11-24T12:02:30Z
ki-updated-at: 2026-12-27T20:00:08Z
---

# KI-TOOL-RIG-CLI-028: Commands report the truth

## Goal

Rig's commands agree with one another where a person levelling a Mac relies on them: `rig upgrade --dry-run` says what is actually outdated, `rig doctor`'s help says what it does, `rig status --unmanaged` and its JSON carry the same sections, one problem has one name across commands, and it is clear which `rig` is the managed one.

`rig doctor` also reports the same npm globals wherever it is run, whatever Node the working directory pins.

`rig apply` makes a missing link companion for a healthy self-updating application, as its dry run promises.

`rig upgrade` reports a skill update the skills CLI found nothing to do for as failed or unavailable, with its cause, rather than completed.

`rig doctor` and `rig apply` say when the resource receipt lacks a service, scheduled job or firewall restriction the apply history shows applied, and name the command that refills it, so a receipt that has lost rows cannot silently stop Rig retiring them.

## Context

On 24 October 2026, levelling sol under Rig 0.8.0, ten inconsistencies were seen and routed to tools-rig as RIG-CLI-CONSISTENCY. The [rig-intake report](https://github.com/krisb/ki-cairn-store/blob/b759e7b4506da8df0c4ca680f577bae82f7cfe57/work-legacy/batch-01-initial/personal/personal.reg.rig-sol/folded/ki.prj.mac-studio-setup/setup/rig-intake.report.md) (20 October to 1 November) proposed one bounded record for the five that are defects seen failing, with four design questions in Discussion and item (8) held with the footprint group. Source: ki.tools's change 11, 4.2, in the Cairn store, `work/ki/ki.tools/11-rig-lane.change.md` (RIG-INTAKE).

The five defects, numbered as reported:

- (3) `rig upgrade --dry-run` lists every declared item as `planned upgrade` (122 on sol) without checking for a newer version, so `brew outdated` is still needed.
- (4) `rig doctor`'s help says "Check whether Rig can operate", but it reports the declared setup's health, and its findings repeat `rig status --problems`.
- (5) `rig status --unmanaged` prints the whole managed table before the unmanaged items, and its listener and skill sections were missing from `--json`.
- (6) the same UTM problem is `drifted` in `status` and `doctor` but `unavailable` in `upgrade --dry-run`.
- (9) with the checkout's `~/.local/bin/rig` ahead of Homebrew's `rig` on PATH, `doctor` says `Installation: local` while `status` and `upgrade` plan for the Homebrew `rig` tool.

A spot check on sol on 24 November 2026, with `rig 0.8.0+dev`: `rig --help` still describes `doctor` as "Check whether Rig can operate"; `rig status --json` now carries `skills` and `ports` keys, so part of (5) may have landed; both `~/.local/bin/rig` and `/opt/homebrew/bin/rig` are on PATH. Planning rechecks each item.

Folded in from KI-TOOL-RIG-CORE-085 (Doctor ignores project Node): Seen in household-terra's package sweep on 3 November 2026 (DOCTOR-NODE-PIN): `rig doctor`, run from inside a repository whose `mise.toml` pins its own Node, reports the npm globals as missing. Not yet diagnosed; the likely cause is that observation resolves `npm` through the working directory's mise pin rather than the global Node. Source: ki.tools's change 11, 4.2, in the Cairn store, `work/ki/ki.tools/11-rig-lane.change.md` (DOCTOR-NODE-PIN). Original line: [the Mac Studio setup messages](https://github.com/krisb/ki-cairn-store/blob/b759e7b4506da8df0c4ca680f577bae82f7cfe57/work-legacy/batch-01-initial/personal/personal.reg.rig-sol/folded/ki.prj.mac-studio-setup/messages.md), 3 November.

Folded in from KI-TOOL-RIG-CORE-086 (Link companions skip self-updaters): Seen on sol on 29 November 2026 while declaring OrbStack for the homelab (personal.homelab in the Cairn store). The Homebrew cask `orbstack` updates itself, and its tool declares `cli.docker` with `owner = "link"` and destination `~/.local/bin/docker`. After the cask was installed, `rig apply --target orbstack --scope tools --dry-run` planned `cli:docker:link(create-if-missing)`, but the apply reported `skipped self-updating` and created no link; `rig status` then showed `orbstack missing cli-missing:docker`. In `rig_command_apply_impl`, `rig_application_apply_skip` returns early for `present:self-updating*`, before the branch that materialises link companions after a native install, so a link added to a healthy self-updating app is never made. The link was made once by hand on sol.

Folded in from KI-TOOL-RIG-CORE-089 (Report empty skill updates): On `sol`, the scheduled `rig-update` job's log (`~/Library/Logs/uk.me.kris.rig.update.log`, lines 73281 and 73288 at capture) shows `skills update` printing "No installed skills found matching: archify" and the same for caveman, while Rig recorded both upgrades as `completed`. The job's launchd environment sets only `HOME` and `PATH`, not `XDG_STATE_HOME`, so the skills CLI looked for its lock under `~/.agents/` rather than `~/.local/state/skills/`, found no skills and exited successfully. The scheduled update has not been updating skills, and nothing said so.

## Boundary

- **In (command consistency):** items (3), (4), (5), (6) and (9) above; help text, specification and tests for them.
- **In (report empty skill updates):** recognising the skills CLI's "nothing matched" outcome on update, whether from its output or a check after the update that the skill is still in the inventory, and reporting it as a failed or unavailable upgrade naming the likely cause; Bats tests with a fake `skills` executable; the user guide.
- **In (link companions skip self-updaters):** materialising missing link companions for a skipped, healthy self-updating application, with the same conflict and unsafe-destination checks as after an install; a Bats test with a self-updating cask fixture and a link companion.
- **In (doctor ignores project node):** diagnosing the cause, making npm-global observation independent of the working directory, and a test in a disposable directory with its own pin.
- **In (receipt gaps):** the doctor warning and apply stderr warning for applied resources the receipt lacks, with their repair command, and the receipt fix they guard: every live apply with resource work merges what it completed and keeps every row it did not retire; specification, user guide, manual page and Bats tests.
- **Out:** removing unmanaged items, item (8), which stays held with the footprint group and the KI-TOOL-RIG-CORE-072 idea; a terminal dashboard, which Kris cancelled; any change to `rig remove`'s preview-by-default, which the specification requires; provider-owned companions and the self-updating skip itself; the scheduled job's environment, which chezmoi fixed; mise's own configuration.

## Cancelled

Cancelled on 27 December 2026 with Kris's agreement, in the Knowledge Islands roadmap cut: the receipt part has landed, and the rest is reporting inconsistencies. It leaves no outstanding change.

## Discussion

Consistency questions carried for planning, not defects: (1) `rig remove` previews by default and needs `--apply`, while `apply` and `upgrade` act by default and take `--dry-run`, which is by specification; (2) `rig upgrade` takes no `--target` or `--scope`, which `rig apply` has; (7) tools take bare `--target` ids, but resources need `--scope resources --target default-application:toml`; (10) progress lines on stderr are on by default and fill the output; (11) RIG-MULTI-TARGET, folded in here from the ki.tools reset map (26 November 2026): on 22 November 2026 on terra several targets in one `rig apply --scope tools` call printed the usage text (Hob Terra, via Kitteth). On sol on 26 November, `rig apply --dry-run --scope tools --target jq --target ripgrep` planned both, as `apply` has accepted a repeated `--target` since f63b044, while `--target jq ripgrep` printed only the usage line, whose `[--target ID]` does not say the flag repeats. Planning decides whether the usage line shows the repeat, and whether `remove`, which takes one `--target`, should take several. Original report: [ki-principal messages, L128](https://github.com/knowledgeislands/ki-principal/blob/fbe4ebb0/+/_WORK/ki/messages.md?plain=1#L128). Captured as triage for Kris to adopt or cancel.

_27 December 2026:_ the receipt-gap warning and the receipt merge are delivered. sol's receipt had emptied because a failure anywhere in its full apply withheld the whole receipt, and a later targeted apply dropped an undeclared row without retiring it.

_13 December 2026:_ defect (3) is fixed: `rig upgrade` and `--dry-run` read `brew outdated` and mark the rest `current`. Defects (4), (5), (6) and (9) remain.
