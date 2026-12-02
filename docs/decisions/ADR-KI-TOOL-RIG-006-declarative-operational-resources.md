---
ki-id: ADR-KI-TOOL-RIG-006
title: 'Declarative Operational Resources'
date: 2026-09-30
ki-status: current
ki-decision-type: architecture
ki-decision-type-url: https://knowledgeislands.info/specifications/decision-records/adr
ki-decision-depends-on: [PDR-KI-TOOL-RIG-001, ADR-KI-TOOL-RIG-003, ADR-KI-TOOL-RIG-005, XDR-KI-TOOL-RIG-001]
---

# ADR-KI-TOOL-RIG-006: Declarative Operational Resources

## Context

Services, scheduled jobs, stable machine settings, and semantic workstation layouts are part of a person's selected setup. Hiding them in provider-local registries prevents Rig from explaining, observing, previewing, or reconciling a complete profile. Treating a whole workstation as one provider creates the same problem: aggregation belongs to the profile, while each native manager owns only its domain.

Long-lived resources need a safe response to deletion from the catalogue. Native managers need enough former identity to retire a removed declaration without treating an alternative selection as deletion or turning Rig state into a competing configuration source.

## Decision

Rig models services, scheduled jobs, typed machine settings, and semantic layouts as first-class managed resources. They use the same profile membership and dependency model as catalogue tools, while retaining explicit native ownership. A complete profile therefore describes the workstation shape that Rig can explain and reconcile.

Built-in resource adapters own supported native operations. External resource providers remain possible only through the explicit executable boundary. Rig performs complete-plan preflight, orders resource dependencies, and keeps minimal per-platform reconciliation receipts solely for safe catalogue-scoped retirement. The declaration remains the source of desired state; native providers remain the source of observation.

Private TCP ports are related operational declarations, but are observation-only. They describe an expected number, bind scope, mode, and qualified owner. Rig may compare that intent with listeners; it never opens, reserves, closes, kills, or publishes a socket.

A semantic layout whose native platform offers no supported write, such as the macOS menu bar, is likewise observation-only. Rig compares it with native evidence and reports drift; apply leaves it unchanged and the owner corrects it by hand.

Detailed resource fields, supported providers, state vocabulary, application rules, and receipt semantics belong to the Specifications.

## Consequences

Rig configuration is the declaration authority for the selected workstation shape, while native systems retain projection, activation, observation, and retirement mechanics. Resource intent remains visible before mutation and can be explained alongside the tools it supports.

Personal values stay in private configuration. Portable resource schema and built-in behaviour belong in Rig. A platform concern not represented by a bounded resource type remains outside Rig or crosses the explicit extension boundary; it does not become a generic workstation script.

## References

- [PDR-KI-TOOL-RIG-001](PDR-KI-TOOL-RIG-001-catalogue-led-working-setup.md) — establishes the catalogue and profile model.
- [ADR-KI-TOOL-RIG-003](ADR-KI-TOOL-RIG-003-declarative-configuration-grammar.md) — establishes inert declarations.
- [ADR-KI-TOOL-RIG-005](ADR-KI-TOOL-RIG-005-provider-execution-contract.md) — establishes orchestration and provider ownership.
- [XDR-KI-TOOL-RIG-001](XDR-KI-TOOL-RIG-001-executable-provider-boundary.md) — defines external execution boundaries.
