---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Pipeline Work Loop (simplified orchestrator)

**For edits to `R/` and `_targets.R`** — use this loop, not the multi-agent fan-out in
[`orchestrator-protocol.md`](orchestrator-protocol.md). Pipeline changes are small and
verifiable; they do not need a committee.

## The loop

```
Plan approved
  │
  Step 1: IMPLEMENT — the minimum change the request requires
  │
  Step 2: VERIFY — Rscript -e "targets::tar_validate()"
  │         then tar_outdated(), and report the blast radius
  │         If validation fails → fix → re-verify
  │
  Step 3: CHECK — walk the quality-gates checklist; re-read the
  │         invariants (INV-1 … INV-9) touched by the change
  │
  └── clean?
        YES → report what changed, what was verified, what was NOT
        NO  → fix blocking items, re-verify
```

**No fan-out. No re-audit rounds. Write, validate, check, report.**

Escalate to the full [`orchestrator-protocol.md`](orchestrator-protocol.md) fan-out only when the
change is genuinely wide — a schema change across all 12 cases, or a rewrite of the aggregation
logic — and the user asks for a review.

## Running the pipeline is not part of the loop

`tar_make()` is a separate, explicitly approved step. See
[`verification-protocol.md`](verification-protocol.md). A task can be complete and correctly
reported with the pipeline never having run — say so.

## Checklist

- [ ] `tar_validate()` clean
- [ ] `tar_outdated()` reported
- [ ] No absolute paths introduced
- [ ] `format = "file"` targets still return paths
- [ ] Invariants touched by the change re-checked
- [ ] Report distinguishes verified from unverified
