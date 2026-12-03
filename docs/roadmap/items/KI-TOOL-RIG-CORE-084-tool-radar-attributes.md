---
ki-id: KI-TOOL-RIG-CORE-084
ki-area: CORE
title: Tool radar attributes
ki-project: rig-hardening
ki-priority: medium
ki-size: m
ki-assignee: owner
ki-status: triage
ki-blocks: []
ki-blocked-by: []
ki-baseline-ref: null
ki-created-at: 2026-11-24T12:02:30Z
ki-updated-at: 2026-12-03T07:19:08Z
---

# KI-TOOL-RIG-CORE-084: Tool radar attributes

## Goal

Every Rig tool may carry optional, validated and exported attributes: a radar ring (Adopt, Trial, Assess, Caution), a radar sector, a purpose and an install method, beside an optional `comment` and a declared `kind` (application, command-line tool, runtime and so on); a tool with no ring or sector simply does not appear on a radar. `rig export` carries them with the tool's provider and install method, never its locator, and `rationale` is deprecated in stages, all through one versioned publication contract change.

## Context

Kris asked on 6 November 2026 for tools-rig to take this up (RIG-RADAR-ATTRIBUTES, MSG-8793d253). The settled rules are chezmoi's KDR-PERSONAL-DOTFILES-001 (tool radar rings): ThoughtWorks rings, assessment only and never selection, ring public and trial status private. The sector overlaps today's `category`. When it lands, chezmoi declares the values and the Rig site adds attribute filters and a radar view; personal-principal's PERSONAL-PRINCIPAL-052, sector radars, is on hold beside it. Kris agreed the capture on 24 November 2026: ki.tools's change 11, 4.2, in the Cairn store, `work/ki/ki.tools/11-rig-lane.change.md` (RIG-RADAR-ATTRIBUTES). Original line: [the Mac Studio setup messages](https://github.com/krisb/ki-cairn-store/blob/b759e7b4506da8df0c4ca680f577bae82f7cfe57/work-legacy/batch-01-initial/personal/personal.reg.rig-sol/folded/ki.prj.mac-studio-setup/messages.md), 6 November, with RADAR-SCHEMA on 3 November.

It also carries KI-TOOL-RIG-CORE-081, merged here on 3 December 2026. Kris chose the `comment` and `kind` fields on 20 October 2026 for the Rig site's tool table (RIG-COMMENT-KIND). The publishing specification still exports `rationale` and excludes provider and installation fields, and publication v1 forbids silently removing a field. The Rig site already renders `comment`. A declared kind overlaps the sector, and an install kind is this record's install method, so one contract change serves both.

## Boundary

- **In:** the optional attributes' schema and validation, `rig show`, review findings, and a narrow public export that respects KDR-PERSONAL-DOTFILES-001's public and private split.
- **In, from KI-TOOL-RIG-CORE-081:** the optional `comment` on tool declarations and in publishing's allowed fields; the declared `kind`; exporting provider and install method; the staged, versioned deprecation of `rationale`; specification and tests.
- **Out:** declaring the values, which chezmoi owns; the site's radar view and rendering; the locator, which is never exported.

## Discussion

Planning settles how the sector relates to `category`, and treats the export as a versioned publication contract change. When it lands, personal.site-rig and chezmoi are told along the tree, as its rollout (ki.tools reset map, 26 November 2026). Captured as triage for Kris to adopt or cancel.

Site side parked (SITE-RIG-PARK a, Kris, 30 November 2026; RIG-LINE a, 1 December 2026): personal.site-rig has closed, so the site's share now waits as triage on the apps-ninja.midnight.rig roadmap, to be told there rather than to the package: attribute filters by purpose and install method, and the held radar view, badge and filter (RADAR-BADGE a), all waiting on this record's ring, sector, purpose and install-method export.

Decided overnight, 3 December 2026, under Kris's overnight grant, after a blind review: KI-TOOL-RIG-CORE-081 is merged here. Its install kind is this record's install method, its kind overlaps the sector, and both needed a versioned change to the publishing contract, so one change is better than two. KI-TOOL-RIG-CORE-082, the guide link, stays separate.
