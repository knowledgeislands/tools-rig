---
ki-id: KI-TOOL-RIG-CORE-086
ki-area: CORE
title: Link companions skip self-updaters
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
ki-created-at: 2026-11-29T12:22:00Z
ki-updated-at: 2026-12-27T13:31:30Z
---

# KI-TOOL-RIG-CORE-086: Link companions skip self-updaters

## Goal

`rig apply` creates a missing `owner = "link"` companion for an application that is already installed and updates itself, as its dry run promises, so that status and doctor stop reporting `cli-missing` for a link Rig could have made.

## Context

Seen on sol on 29 November 2026 while declaring OrbStack for the homelab (personal.homelab in the Cairn store). The Homebrew cask `orbstack` updates itself, and its tool declares `cli.docker` with `owner = "link"` and destination `~/.local/bin/docker`. After the cask was installed, `rig apply --target orbstack --scope tools --dry-run` planned `cli:docker:link(create-if-missing)`, but the apply reported `skipped self-updating` and created no link; `rig status` then showed `orbstack missing cli-missing:docker`. In `rig_command_apply_impl`, `rig_application_apply_skip` returns early for `present:self-updating*`, before the branch that materialises link companions after a native install, so a link added to a healthy self-updating app is never made. The link was made once by hand on sol.

## Boundary

- **In:** materialising missing link companions for a skipped, healthy self-updating application, with the same conflict and unsafe-destination checks as after an install; a Bats test with a self-updating cask fixture and a link companion.
- **Out:** provider-owned companions, which still need the provider's reinstall; changing the self-updating skip itself.

## Cancelled

Merged into KI-TOOL-RIG-CLI-028, Commands report what is true: Its dry run promises a link the apply then skips, the same disagreement between commands. Its goal, context and boundary are folded there.

## Discussion

Captured as triage for Kris to adopt or cancel.
