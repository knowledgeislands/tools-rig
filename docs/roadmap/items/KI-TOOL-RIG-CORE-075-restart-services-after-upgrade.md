---
ki-id: KI-TOOL-RIG-CORE-075
ki-area: CORE
title: Restart services after upgrade
ki-project: rig-hardening
ki-priority: medium
ki-size: m
ki-assignee: owner
ki-status: cancelled
ki-resolution: rejected
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-10-30T02:30:00Z
ki-updated-at: 2026-12-27T20:00:08Z
---

# KI-TOOL-RIG-CORE-075: Restart services after upgrade

## Goal

When `rig upgrade` advances a uv-installed tool, a running service that names that tool through its `tool` subject link runs the new version afterwards, and `rig doctor` reports any running service whose process started before its uv-installed tool was last changed.

## Context

`rig upgrade` advanced the uv tool `headroom`, and the always-on Headroom proxy kept running the old version until it was restarted by hand. Nothing reported the stale process: `rig doctor` checks that a service is loaded and running, not which installed version it runs.

[RIG-ORCH-048](../../specs/orchestration.md#rig-orch-048--services-follow-their-tools-version) already restarts a stale service whose tool is a Homebrew formula, but only an installed Homebrew formula is observable, so a service whose tool is uv-installed is never judged stale. The link the behaviour needs, a service's subject `tool`, already exists in the schema.

## Boundary

- **In:** observing when a uv-installed tool was last installed or upgraded; restarting after a successful upgrade each selected running service whose `tool` names it, reporting each restart per task; a dry-run preview that lists them; a doctor finding for a running service whose process start time precedes that time; specification, tests and guide.
- **Out:** tools installed any other way, services started by a third-party supervisor, scheduled jobs, restarting services whose tool did not change, and any live restart on `sol` or `terra` during delivery.

## Cancelled

Cancelled on 27 December 2026 with Kris's agreement, in the Knowledge Islands roadmap cut: it happened once, and restarting by hand works. It leaves no outstanding change.

## Discussion

Untriaged: adopt it under `ki-work next` and plan it under `ki-work plan`.
