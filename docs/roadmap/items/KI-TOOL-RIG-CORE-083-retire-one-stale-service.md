---
ki-id: KI-TOOL-RIG-CORE-083
ki-area: CORE
title: Stale and interrupted launchd jobs
ki-project: rig-hardening
ki-priority: medium
ki-size: l
ki-assignee: owner
ki-status: triage
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-11-24T12:02:30Z
ki-updated-at: 2026-12-27T13:31:31Z
---

# KI-TOOL-RIG-CORE-083: Stale and interrupted launchd jobs

## Goal

Rig retires a launchd service or scheduled job that is no longer declared for this Mac, whether its declaration left the Mac's profile or was deleted from the configuration: `rig apply` unloads it and removes the plist it rendered, so a retired job leaves nothing on disk, and a person can retire one such job on its own without reconciling every live service at once.

A launchd apply that is killed or interrupted before it finishes also leaves a row in apply history, so `rig doctor` reports the resource as interrupted rather than showing nothing.

## Context

Three reports describe the same fault:

- **RIG-RETIRE-ONE.** Retiring one switched-off service, Paperclip's leftover launch file on terra, meant reconciling all eight live services at once; the ask is a way to retire one stale resource on its own.
- **RIG-RETIRE** (from household-sol). Rig cannot retire a job that leaves a Mac's profile, so each job moved to another Mac is unloaded by hand.
- **Deleted declarations** (26 December 2026). A clean-out of the Harbour jobs found that a launchd job whose declaration has been deleted keeps its plist in `~/Library/LaunchAgents`. Rig already retires resources it owns during apply, so the gap is in how it finds a resource whose declaration is gone rather than one marked for retirement.

Source for the first two: ki.tools's change 11, 4.2, in the Cairn store, `work/ki/ki.tools/11-rig-lane.change.md` (RIG-RETIRE-ONE). Original ask: [the Mac Studio setup discussions](https://github.com/krisb/ki-cairn-store/blob/b759e7b4506da8df0c4ca680f577bae82f7cfe57/work-legacy/batch-01-initial/personal/personal.reg.rig-sol/folded/ki.prj.mac-studio-setup/discussions.md), RIG-ASKS.

Folded in from KI-TOOL-RIG-CORE-078 (Record interrupted launchd applies): On 12 November 2026 a `rig apply --scope resources` on `sol` was killed while booting out `com.stablyai.orca.serve`. `rig_history_begin` in `src/rig/25-apply-history.bash` only reserves an attempt and `rig_history_complete` writes the row once the native apply returns, so the interrupted apply left no row: the last `service:orca-serve` row was from 8 November, and nothing in Rig showed that the agent had been unloaded. The evidence is in the dotfiles repository's record PERSONAL-DOTFILES-UE-141, which proposed this as the third of three fixes. KI-TOOL-RIG-CORE-077 delivers the first two. Source revision at capture: `c552d7f2fcb83194a5c92776a24898e37902fcda`.

## Boundary

- **In (stale jobs):** finding plists Rig rendered whose declarations no longer exist for this host, from Rig's own state or a marker in the plist, never by guessing from names; retiring them on apply, with `rig status` or `rig doctor` reporting them first; selecting one service or scheduled job for retirement on its own; unloading it and removing its rendered launch file; specification, and Bats tests under the isolation helper only.
- **In (record interrupted launchd applies):** writing a started row, or an equivalent durable marker, before a launchd apply acts; reconciling it on completion; a doctor finding for an attempt that never completed; specification and tests.
- **Out:** plists Rig did not render; system-domain jobs, which keep their attended grant; reloading unchanged agents, which KI-TOOL-RIG-CORE-077 owns; removing applications or their data; host-specific software retirement, held as the KI-TOOL-RIG-CORE-074 idea; reproducing the defect against a live workstation; the no-op reconcile and the hosting-caller refusal, which KI-TOOL-RIG-CORE-077 owns; providers other than launchd unless the same transaction serves them without extra cost.

## Discussion

Open points for planning:

- How Rig recognises a plist as its own once the declaration is gone: recorded state, or an ownership key written into each rendered plist. Every rendered plist already opens with a comment naming Rig and its declaration, under [RIG-ORCH-023](../../specs/orchestration.md#rig-orch-023--built-in-macos-resource-adapters).
- Whether apply retires such a job without a prompt, or reports it and retires it only when asked.
- Whether the single-job retirement is a targeted `rig remove` or a removal tracked from apply history when a job leaves the profile.

KI-TOOL-RIG-CORE-091, the deleted-declaration report, was merged here on 26 December 2026: it is the same fault as RIG-RETIRE, and one design for recognising Rig's own orphaned plists serves both. Captured as triage for Kris to adopt or cancel.
