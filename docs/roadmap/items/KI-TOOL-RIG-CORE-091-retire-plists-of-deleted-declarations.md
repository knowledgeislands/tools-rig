---
ki-id: KI-TOOL-RIG-CORE-091
ki-area: CORE
title: Retire deleted-declaration plists
ki-project: rig-hardening
ki-priority: medium
ki-size: s
ki-assignee: owner
ki-status: cancelled
ki-resolution: merged
ki-resolution-target: KI-TOOL-RIG-CORE-083
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-12-26T21:00:00Z
ki-updated-at: 2026-12-26T21:00:00Z
---

# KI-TOOL-RIG-CORE-091: Retire plists of deleted declarations

## Goal

When a launchd job's declaration is deleted from a person's Rig configuration, `rig apply` retires the job it once rendered, unloading it and removing its plist, so a retired job leaves nothing on disk.

## Context

A clean-out of the Harbour jobs found that Rig does not retire a launchd plist whose declaration has been deleted: the job's plist stays in `~/Library/LaunchAgents`. Rig already retires resources it owns during apply, so the gap is in how it finds a resource whose declaration is gone rather than one marked for retirement.

## Boundary

- **In:** finding plists Rig rendered whose declarations no longer exist, from Rig's own state or a marker in the plist, never by guessing from names; retiring them on apply, with `rig status` or `rig doctor` reporting them first; Bats tests under the isolation helper only.
- **Out:** plists Rig did not render; system-domain jobs, which keep their attended grant; reproducing the defect against a live workstation.

## Cancelled

Merged into KI-TOOL-RIG-CORE-083, which carries the same fault from household-sol (RIG-RETIRE) and now holds this record's evidence, boundary and open points.

## Discussion

Open points for the owner:

- How Rig recognises a plist as its own once the declaration is gone: recorded state, or an ownership key written into each rendered plist.
- Whether apply retires such a job without a prompt, or reports it and retires it only when asked.
