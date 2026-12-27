---
ki-id: KI-TOOL-RIG-CORE-090
ki-area: CORE
title: Downloads agent output check
ki-project: rig-hardening
ki-priority: low
ki-size: s
ki-assignee: owner
ki-status: cancelled
ki-resolution: rejected
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-12-06T12:00:00Z
ki-updated-at: 2026-12-27T12:00:00Z
---

# KI-TOOL-RIG-CORE-090: Downloads agent output check

## Goal

`rig doctor` reports, as information, the regular files in `~/Downloads` that are not symlinks, so that agent output left there is seen and moved to the source store's `-/` folder, leaving at most a symlink.

## Context

Files finished for Kris go in the OneDrive source store's `-/` folder, with at most a symlink in `~/Downloads`, and every such rule lands as a rubric item. `ki repo audit` audits one repository and cannot reach `~/Downloads`, so this check belongs to the workstation surface, `rig doctor`. The tidiness items for `+/` and `-/` are drafted for Gilder in `ki-repo`'s WORK family, and need no tools-ki code.

At capture `~/Downloads` on sol holds eight regular files and no symlinks, among them Kris's own downloads, so attribution to an agent is not reliable.

## Boundary

- **In:** an information-only doctor line per regular file, or a count with the names, for non-symlink regular files directly in `~/Downloads`, skipping `.localized` and hidden files; symlinks are never reported; no change to the verdict, to the finding count or to the check coverage contract unless the owner decides otherwise; Bats tests with a fixture `HOME`; the user guide.
- **Out:** moving, deleting or writing any file; the delivery rule's wording, which is `ki-repo` standard 4.4 (Gilder); a warning on files matched by bot-output conventions, until the owner says which conventions count.

## Cancelled

Cancelled by Kris on 2026-12-27 under ki.tools' roadmap shrink (cairn.apex change 10): the Knowledge Islands set keeps only what it needs to be usable without continuing upkeep, and this is not part of it. No work was done; nothing is outstanding.

## Discussion

Open points for the owner:

- Whether information alone is enough, or files matching an agreed bot-output pattern (for example a date-prefixed name, or a `.md` written after 6 December 2026) should warn.
- Whether doctor's read-only, declared-setup scope covers a personal folder at all, or this belongs to a Hob housekeeping check instead.
- Where Downloads lives on a non-default setup (XDG user directories on Linux).

Not implemented: the design is unclear on attribution and scope, and doctor's output tests assert the exact coverage and checks text. Untriaged: adopt it under `ki-work next`.
