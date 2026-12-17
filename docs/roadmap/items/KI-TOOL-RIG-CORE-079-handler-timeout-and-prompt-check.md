---
ki-id: KI-TOOL-RIG-CORE-079
ki-area: CORE
title: Handler wait follow-up
ki-purpose: corrective
ki-component: orchestration
ki-kind: deliver
ki-project: rig-hardening
ki-status: ready
ki-horizon: next
ki-priority: medium
ki-size: s
ki-assignee: repo/tools-rig
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-11-22T11:30:00Z
ki-updated-at: 2026-12-03T07:19:08Z
---

# KI-TOOL-RIG-CORE-079: Handler Wait Follow-up

## Goal

A mistyped handler-confirmation setting can no longer make an attended `rig apply` wait for ever, and the confirmation wait that KI-TOOL-RIG-CORE-070 added is seen working once against a real macOS prompt.

## Context

Kris accepted KI-TOOL-RIG-CORE-070 under ACCEPT-THREE a on Orca item 153, 22 November 2026: "Accept, with the follow-up". The decision is recorded in the Cairn store's ki.summit change document `work/ki/ki.summit/20-ki-sop-main-legacy.change.md`, section 4.2. This record is that follow-up.

The blind review of 18 November found, and the 070 review brief of 22 November reproduced, that `rig_default_application_confirmed` in `src/rig/29-default-applications.bash` never checks that `RIG_HANDLER_CONFIRMATION_TIMEOUT` is a whole number. A value such as `2m` or `1.5` makes the `[ ... -le 0 ]` and `[ ... -ge ... ]` tests error out quietly, neither branch returns, and an attended apply polls until it is interrupted. `RIG_HANDLER_CONFIRMATION_INTERVAL` is read the same way. Neither variable is set in the dotfiles, the shell or Rig's configuration today, so the defect cannot trigger now.

070's own record left the attended prompt untested: its Verification says "Not run: an attended `rig apply` raising the real macOS prompt", and the prompt has only been characterised on terra.

## Boundary

- In: validating both variables, falling back to the default with one warning when a value is not a whole number of zero or more (or, for the interval, of one or more); Bats cases for the fallback; the guide, specification, manual page and changelog lines on the variables; one attended check of the wait against a real prompt, recorded here.
- Out: telling a declined prompt from an unanswered one; KI-TOOL-RIG-CORE-069's dynamic-type setter error; any change to which application handles a file; a release, which is Kris's.

## Pull

### Approach

In `rig_default_application_confirmed` (`src/rig/29-default-applications.bash`), validate `RIG_HANDLER_CONFIRMATION_TIMEOUT` and `RIG_HANDLER_CONFIRMATION_INTERVAL`: a value that is not a whole number in range falls back to the default (120 at a terminal or 0 unattended for the timeout, 2 for the interval) with one `rig:` warning naming the variable. Reassemble `bin/rig`. Say in the guide, the orchestration specification, the manual page and the changelog that an out-of-range value falls back to the default. Then, at the next attended handler change on either Mac, with Kris at the terminal, run `rig apply --target default-application:ID` and record in the Review whether an accepted prompt was recorded as applied; this is Kris's act, and the record waits for it before review. The attended check must not be forced by changing a live handler just to raise the prompt.

### Acceptance

`bats tests/rig-default-applications.bats </dev/null` passes, with new cases for `2m`, `1.5`, an empty string and a negative timeout and for a zero or non-numeric interval, each finishing within its budget. `scripts/assemble-rig --check`, `shellcheck` and `bash -n` over the changed module and `bin/rig` pass. The attended check is recorded in the Review with its date, the Mac and the outcome.

### Dependencies

None for the validation. KI-TOOL-RIG-CORE-070 is on `main` and shipped in v0.8.0. The attended check needs Kris at a Mac with a handler to change.

### Open questions

None blocks the first step.

### Repositories

tools-rig.

### Package

Held by `repo/tools-rig`.

## Discussion

### Why fall back rather than refuse

Refusing the run for a mistyped tuning variable would block every other resource in the apply. Falling back to the documented default with a warning keeps the apply bounded and tells the person what was ignored, which is the fix the blind review proposed.
