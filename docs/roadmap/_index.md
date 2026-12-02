---
ki-areas: { CLI: 29, CORE: 89, DIST: 12, MIG: 8 }
ki-work: ki.sop.tools
---

# Roadmap issue ledger

This ledger reserves fixed issuing-area namespaces. Allocate the next work item in its area as one greater than that area's high-water mark; never lower a value or reuse an issued number after a record is pruned. Reserve a number by committing this ledger's advance on its own before writing the record. Areas are not mutable themes or groups.

- `CLI` reserves through `029`.
- `CORE` reserves through `089`.
- `DIST` reserves through `012`.
- `MIG` reserves through `008`.
