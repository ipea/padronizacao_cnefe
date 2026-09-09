---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Quality Review — the pre-commit checklist

> **Framing, honestly stated.** There is **no numeric quality score** in this repo and no
> automated gate. No `quality_score.py`, no `.githooks/pre-commit`, no `install-hooks.sh` — and
> none is possible here, since Python is not installed on this machine. What follows is a
> checklist a human or `/commit` walks; it blocks nothing on its own.

---

## The checklist

Every item is mechanically checkable. `/commit` runs it and reports each line; a failing line
halts and asks, it does not silently proceed.

```
[ ] Rscript -e "targets::tar_validate()" exits clean
[ ] No absolute paths in R/ or _targets.R  (no L:/, C:/, ~/ )
[ ] No T / F literals — TRUE / FALSE only
[ ] Explicit na.rm= on mean() / sum() / quantile() / max() over data columns
[ ] No == comparison between doubles
[ ] format = "file" targets still return the paths they wrote      (INV-2)
[ ] Output schema unchanged, or the change is reflected in CLAUDE.md (INV-1)
[ ] Domain constants untouched, or the change was explicitly approved
[ ] Session log for today exists in quality_reports/session_logs/
```

The greps behind the mechanical lines:

```bash
grep -rnE "['\"][A-Za-z]:[/\\\\]|['\"]~/" R/ _targets.R      # absolute paths
grep -rnE "(^|[^A-Za-z._])[TF]([^A-Za-z0-9._]|$)" R/         # T / F literals
grep -rnE "\b(mean|sum|quantile|max|min)\(" R/               # inspect each for na.rm
```

## Severity

| Severity | Issue | Action |
|---|---|---|
| Blocking | `tar_validate()` fails | Fix before commit |
| Blocking | Absolute path in `R/` or `_targets.R` | Fix before commit |
| Blocking | Invariant violated (INV-1 … INV-9) | Fix, or get explicit approval for the change |
| Warn | `T`/`F`, missing `na.rm=`, float `==` | Fix unless there is a stated reason |
| Warn | Missing session log | Write it |

An override is the user's call, stated in words ("commit anyway" plus a reason), and the reason
goes in the commit body.

## Tolerances

This pipeline is deterministic — no RNG anywhere in `R/`. Re-running the same code on the same
input must produce byte-identical parquet. Any difference is a bug, not Monte Carlo noise.

The one place tolerance applies is comparing **across `versao_dados` releases**, where the input
CNEFE extract or the census tracts may have changed. There the question is not "is it identical"
but "is the difference explained" — see [`replication-protocol.md`](replication-protocol.md).

## Cross-references

- [`content-invariants.md`](content-invariants.md) — INV-1 … INV-9, the blocking-severity list.
- [`verification-protocol.md`](verification-protocol.md) — how to verify, before this gate runs.
- [`../skills/commit/SKILL.md`](../skills/commit/SKILL.md) — the skill that walks this checklist.
