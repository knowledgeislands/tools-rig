---
ki-id: KI-TOOL-RIG-CORE-089
ki-area: CORE
title: Report empty skill updates
ki-project: rig-hardening
ki-priority: medium
ki-size: s
ki-assignee: owner
ki-status: cancelled
ki-resolution: merged
ki-resolution-target: KI-TOOL-RIG-CLI-028
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-12-02T07:40:00Z
ki-updated-at: 2026-12-27T13:31:30Z
---

# KI-TOOL-RIG-CORE-089: Report empty skill updates

## Goal

When `rig upgrade` asks the skills CLI to update a skill and the CLI finds nothing to update, Rig reports that skill's upgrade as failed or unavailable, with the cause, rather than `completed`.

## Context

On `sol`, the scheduled `rig-update` job's log (`~/Library/Logs/uk.me.kris.rig.update.log`, lines 73281 and 73288 at capture) shows `skills update` printing "No installed skills found matching: archify" and the same for caveman, while Rig recorded both upgrades as `completed`. The job's launchd environment sets only `HOME` and `PATH`, not `XDG_STATE_HOME`, so the skills CLI looked for its lock under `~/.agents/` rather than `~/.local/state/skills/`, found no skills and exited successfully. The scheduled update has not been updating skills, and nothing said so.

At source revision `943d60d`, the skill upgrade runs `"$executable" update NAME --global --yes` (`src/rig/40-publication-lifecycle.bash:527`) and treats a zero exit as success.

## Boundary

- **In:** recognising the skills CLI's "nothing matched" outcome on update, whether from its output or a check after the update that the skill is still in the inventory, and reporting it as a failed or unavailable upgrade naming the likely cause; Bats tests with a fake `skills` executable; the user guide.
- **Out:** the scheduled job's missing `XDG_STATE_HOME`, a chezmoi declaration fix now in place; skill version pins, which KI-TOOL-RIG-CORE-088 delivered.

## Cancelled

Merged into KI-TOOL-RIG-CLI-028, Commands report what is true: Its upgrade reports completed for skills it did not update, the same false report. Its goal, context and boundary are folded there.

## Discussion

**Related records.** Related to KI-TOOL-RIG-CORE-088, whose build found it.

Found by Ferris's (ki.tools) build of KI-TOOL-RIG-CORE-088 on 2 December 2026, while checking the environment Rig's scheduled jobs get after Loreward's blind review asked for it. Untriaged: adopt it under `ki-work next` and plan it under `ki-work plan`.
