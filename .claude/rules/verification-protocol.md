---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Task Completion Verification Protocol

**Every task that touches `R/` or `_targets.R` ends with verification.** Claiming a change works
without having checked is the failure mode this rule exists to prevent.

---

## The default check (always, costs seconds)

```bash
Rscript -e "targets::tar_validate()"
```

Validates the DAG — target names, dependencies, function availability — and **runs nothing**.
It catches the most common breakage after an edit to `R/`: a renamed or removed function that
`_targets.R` still references.

Then, to show the blast radius of the change:

```bash
Rscript -e "targets::tar_outdated()"
```

Report which targets a re-run would invalidate. Do not act on it — surface it.

## Never run the pipeline unprompted

`targets::tar_make()` reads CNEFE through `{ipeadatalake}` (IPEA network only), takes a long time,
and overwrites `data/`. **Ask before every run**, including a partial `tar_make(names = ...)`.
If the user approves, prefer the narrowest scope that tests the change — a single branch
(`tar_make(names = agregacao, branches = 1)`) over a full sweep.

## When outputs changed: read one back

If the task modified `agregacao.R`, `uniao_agregados.R`, `padronizacao.R` or the schema, and the
user approved a run, verify the artifact rather than trusting the exit code:

```r
p <- list.files("data/cnefe_agregados_particionados/2022", recursive = TRUE,
                pattern = "parquet$", full.names = TRUE)[1]
tb <- arrow::read_parquet(p, as_data_frame = FALSE)
tb$schema          # types match schema_cnefe?
nrow(tb)           # plausible, and comparable to the previous versao_dados?
```

Check, and state in the report: schema types unchanged, row count in a plausible range, `lon`/`lat`
at 6 dp, `desvio_metros` never below 6, `cod_setor` `NA` only where `n_setor > 1`.

## Invariant check after structural changes

Changes to `selecionar_colunas()`, `schema_cnefe`, or the folder-naming logic must be checked
against [`content-invariants.md`](content-invariants.md) INV-1: the 12 cases, the 12 directories
on disk, and the table in `CLAUDE.md` all still agree.

## Reporting

State plainly what was verified and what was not. "`tar_validate()` passes; the pipeline was not
run, so the output schema is unverified" is a complete and acceptable report. A silent claim that
something works is not.

## Checklist

```
[ ] tar_validate() exits clean
[ ] tar_outdated() reported to the user
[ ] Pipeline runs only with explicit approval, narrowest scope first
[ ] If outputs changed: one parquet read back, schema + row count checked
[ ] If structure changed: INV-1 re-checked across function, disk, CLAUDE.md
[ ] Report says what was verified AND what was not
```
