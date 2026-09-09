# Workflow Quick Reference

**Model:** Contractor (you direct, Claude orchestrates)

---

## The Loop

```
Your instruction
    ↓
[PLAN] (if multi-file or unclear) → Show plan → Your approval
    ↓
[EXECUTE] Implement, verify, done
    ↓
[REPORT] Summary + what's ready
    ↓
Repeat
```

---

## I Ask You When

- **Design forks:** "Option A (fast) vs. Option B (robust). Which?"
- **Code ambiguity:** "Spec unclear on X. Assume Y?"
- **Running the pipeline:** any `tar_make()` — always, every time
- **Domain constants:** changing the 0.95 percentile, the +6 m GPS floor, the `nv_geo_coord` filter, or the output schema
- **Scope question:** "Also refactor Y while here, or focus on X?"

---

## I Just Execute When

- Code fix is obvious (bug, pattern application)
- Verification (`tar_validate()`, `tar_outdated()`, parquet read-back)
- Documentation (session logs, plans, commit messages)
- Reading data for diagnosis (`tar_read()`, `arrow::read_parquet()` on existing outputs)

---

## Pre-Commit Checklist (no numeric score — see `rules/quality-gates.md`)

```
[ ] Rscript -e "targets::tar_validate()" exits clean
[ ] No absolute paths (no L:/, no C:/, no ~/) in R/ or _targets.R
[ ] No T / F literals; explicit na.rm= on mean/sum/quantile
[ ] No == on doubles
[ ] Target functions still return the paths they wrote
[ ] Output schema unchanged, or the change is documented in CLAUDE.md
[ ] Session log for today exists in quality_reports/session_logs/
```

---

## Non-Negotiables

- **Paths:** relative to repo root (`./data/...`). Never absolute, never `L:/...`
- **Threads:** `data.table::setDTthreads(1)` inside target functions — `crew` handles parallelism
- **Target contract:** `format = "file"` targets return paths, not data
- **Parquet writes:** `compression = "zstd"`, `compression_level = 22`
- **Coordinates:** rounded to 6 decimal places before write; CRS EPSG:4674
- **`desvio_metros`:** always carries the +6 m GPS floor
- **Naming:** Portuguese domain terms stay verbatim (`padronizacao`, `agregacao`, `desvio_metros`, `caso`)
- **No Python:** nothing in this repo may depend on `python`/`python3` — it is not installed

---

## Preferences

**Reporting:** concise. Bullets over prose; details on request.
**Code changes:** minimum necessary to address the request. No opportunistic refactors.
**Visuals:** publication-ready or not at all.
**Session logs:** always (post-plan, incremental, end-of-session).
**Repetition:** decisions get written to `MEMORY.md` as `[LEARN]` entries so they are not re-litigated.

---

## Next Step

You provide task → I plan (if needed) → Your approval → Execute → Verify → Done.
