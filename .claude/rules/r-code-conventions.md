---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# R Code Standards — a `targets` data pipeline

**Standard:** Senior data-engineer quality. Code that a collaborator can re-run, and that a
reviewer can check against the published outputs.

> **Scope:** `R/` here is **pipeline code sourced by `tar_source("./R")`**, not an R package.
> There is no `DESCRIPTION`, no `NAMESPACE`, no `man/`. CRAN conventions do not apply; the
> `targets` contract does.

---

## 1. The `targets` contract

- Every target function is called by `_targets.R` and, for `format = "file"` targets, **returns
  the file path(s) it wrote** — a character vector, nothing else. This is what `targets` hashes.
- Functions take their inputs as arguments (`codigo_uf`, `versao_dados`, upstream file paths).
  No reaching for globals, no `<<-`.
- Output directories are created inside the function with
  `dir.create(..., recursive = TRUE)` guarded by `if (!dir.exists(...))`.
- `data.table::setDTthreads(1)` at the top of any target function that uses `data.table` — `crew`
  already parallelises across branches, and nested threading oversubscribes the machine.
- No `library()` calls in `R/`. Packages are declared in `tar_option_set(packages = ...)`;
  everything else is `pkg::fun()`.

## 2. Paths

- **Always relative to the repo root:** `"./data/..."`, `"./data_raw/..."`. Build them with
  `file.path()`, never string concatenation with `/`.
- No absolute paths, no drive letters, no `~`. A hardcoded `L:/...` breaks every other machine
  and every `crew` worker.

## 3. Naming and documentation

- `snake_case`, verb-noun for functions (`agregar_cnefe`, `identificar_setores`, `unir_cnefe_agregado`).
- **Portuguese domain terms stay in Portuguese** — `padronizacao`, `agregacao`, `logradouro`,
  `desvio_metros`, `caso`. Do not anglicise identifiers or column names; downstream `{geocodebr}`
  depends on them.
- Comments explain **why**, not what. The existing comments in `R/agregacao.R` that justify the
  case-1–4 and case-1–8 filters are the model: they record a decision, with its reasoning.
- Any magic number carries a source. `+6` metres cites the IBGE GPS-error document; `0.1` km²
  cites the h3 res-9 comparison; `0.95` is the trimming percentile. Keep those citations attached.

## 4. `data.table` idioms

- By-reference updates (`:=`) and update-joins (`DT[i, on = ..., col := i.col]`) are the house
  style — they are why this pipeline fits in memory. But:
  - **`data.table::copy()` before mutating a shared object.** `agregar_cnefe()` copies `cnefe`
    per case for exactly this reason; a missing copy leaks case *k*'s filtering into case *k+1*.
  - Inside a `j` expression, **an expression cannot see a column you are assigning in the same
    call**. If you compute `cod_setor = f(cod_setor)` and `n_setor = uniqueN(cod_setor)` in one
    `.()`, be explicit about which value `uniqueN()` sees and order the expressions accordingly.
- `setindex(DT, NULL)` and `setDF()` before writing, to keep the parquet small.
- `uniqueN()` over `length(unique())`; `.N` over `nrow()` inside `j`.

## 5. `arrow` / parquet

- **Schema first.** Build an `arrow::schema()`, subset it to the columns actually written, and
  pass it to `as_arrow_table()`. Never let the writer infer types.
- `cep` is a **string** — leading zeros. `code_muni` is `int32`, `cod_setor` is `int64`.
- Write with `compression = "zstd"`, `compression_level = 22`.
- Partition by `estado=XX` directories; the partition key is a real column too.

## 6. Numerical discipline

- **No float equality.** Never `==` on doubles (coordinates, distances, areas). Use
  `abs(a - b) < tol` or `all.equal()`.
- **Explicit `na.rm=`** on `mean()`, `sum()`, `quantile()`, `max()`, `min()` over data columns.
  Never rely on the default — an unexpected `NA` should be a decision, not a silent `NA` output.
- **`TRUE` / `FALSE`, never `T` / `F`.** They are reassignable variables.
  (`R/agregacao.R` still has `lonlat = T` in several helpers — fix on next touch.)
- **Guard degenerate groups.** A group of one point has zero dispersion and no meaningful
  quantile; `quantile()` on length-1 input returns that point. Any new aggregation helper must
  state what it does for `n = 1` and for all-identical points.
- Integer literals for counts (`1L:12L`), pre-allocate before loops
  (`vector("character", 12)`), never grow with `c()`.

## 7. Messaging

- Progress via `cli::cli_progress_step()` / `cli_progress_done()`, as `agregar_cnefe()` does.
- `message()` / `warning()` for anything else. No `print()` or `cat()` in pipeline functions —
  they are uncontrollable inside `crew` workers.

## 8. Reproducibility

- **This pipeline has no RNG.** No `set.seed()` is needed or wanted; if you introduce randomness,
  that is a design change to raise with the user first.
- Dependencies are pinned by `renv.lock`. After adding a package, `renv::snapshot()` — and add it
  to `tar_option_set(packages = ...)` too, or the workers will not have it.
- Dead code stays only if it is labelled. `R/agregacao.R` carries unused linear-interpolation
  variants (`mean_coord_2step_numero()`, `get_aprox_coord()`, …); they are experiments, and a
  reader must be able to tell that at a glance.

## 9. Line length

Keep lines ≤ 100 characters. Exception: a formula or distance computation may exceed it when
breaking would obscure the maths **and** an inline comment explains the operation.

## 10. Checklist

```
[ ] format = "file" target functions return the paths they wrote
[ ] All paths relative; file.path() used; no drive letters
[ ] setDTthreads(1) in target functions; no library() in R/
[ ] copy() before per-case mutation of a shared data.table
[ ] arrow schema declared explicitly; cep stays character
[ ] No float ==; explicit na.rm=; TRUE/FALSE not T/F
[ ] Degenerate groups (n = 1, identical points) handled deliberately
[ ] Magic numbers carry their source
[ ] Portuguese domain names untouched
```

## Cross-references

- [`content-invariants.md`](content-invariants.md) — INV-1 … INV-9, the properties this code must preserve.
- [`verification-protocol.md`](verification-protocol.md) — what to run after editing.
- [`../agents/r-reviewer.md`](../agents/r-reviewer.md) — the agent that reviews against this rule.
