# Plan — pipeline optimisation, round 2 (2026-12-04)

**Status:** COMPLETED 2026-12-04 (Tier 1; results in `quality_reports/issues/2026-12-04_optimisation-tier1/`) — user decision 2026-12-04: **implement Tier 1 only**; Tier 2 and `ncores` stay untouched. Verify on **AC and RO**, old code vs new code, reporting wall-clock per function and result identity.
**Scope (approved):** `R/agregacao.R`, `R/padronizacao.R`, `R/identificacao_setor.R`
**Method:** three parallel read-only reviewers (aggregation path / tract identification / standardisation + orchestration) → one adversarial prune. Synthetic benchmarks only; `data/` untouched; no `tar_make()`.

## Context

The next full run reprocesses all 27 UFs (`padronizacao` invalidated, `versao_dados` = v0.6.0, IPEA network). The 2026-09 plan already took the aggregation path from 5005 s → 456 s on AC by fusing the two-stage summary and adding the singleton fast path. What is left is dominated by (a) two `terra::distance()` calls per multi-point group (~1.3 ms fixed overhead each, millions of groups × 12 cases), (b) `stringr::word()` per row in `padronizar_cnefe()` (~21 µs/row → ~8 min on SP alone, on the critical path), and (c) scheduling: SP is the 20th UF in `codigo_uf`, so the run ends with SP alone on one worker.

Because `padronizacao`/`identificacao_setor` are already outdated, code changes to them cost no extra reruns now. Conversely the md5-vs-v0.5.0 check from MEMORY.md is no longer valid for `agregacao` (inputs changed: RO re-release, new tract step) — byte-identity must be **old code vs new code on the same input**, per UF, in a sandbox.

Respected as settled (not re-proposed): zstd 22, per-case `copy()`, rolling cases up, GForce `gmean` (shown to flip written floats by 1 ULP → changes output after `round(,6)` + float cast), haversine replacement for terra, `length()` hoisting, 1 km snap policy, step order.

## Tier 1 — do now (all byte-identical by construction)

### 1. Vectorise the two-stage spatial summary — `R/agregacao.R:127–147`, `:331–362`
Replace the per-group `{ resumo_espacial_duas_etapas(...) }` j-block with:
1. `cnefe_filtrado[, gid := .GRP, by = colunas_agregacao]`; stable `setorder(gid)` (preserves within-group row order, which `mean()` accumulation depends on).
2. Singletons (`.N == 1`) pass through with `desvio = 0` (87 % of groups).
3. Multi-point groups: centroid via `{ list(base::mean(lon), base::mean(lat)) }` by `gid` — **braces are mandatory** to defeat GForce `gmean`.
4. **One** `terra::distance(centroid_rows, point_rows, lonlat = TRUE, pairwise = TRUE)` for all rows.
5. Per-group threshold with plain `quantile(d, 0.95, names = FALSE)` by `gid`, only on the ~13 % multi-point groups — do **not** hand-roll type-7 quantile; `quantile()` on a short vector is ~20 µs vs the ~1.3 ms of terra calls it replaces, zero numerical risk.
6. Keep points `d <= q`, trimmed means again via braced `base::mean`, second pairwise `terra::distance`, `max` by `gid` (GForce `gmax` is exact), `round(, 1)`.
Prerequisite in the same edit: vectorise `cod_setor`/`n_setor` (`:130–143`) via `unique(DT[, .(gid, cod_setor)])` → `.N` and first value by `gid`; `cod_setor = fifelse(n == 1L, first, NA_real_)`, `n_setor = fifelse(n == 1L & is.na(first), 0L, n)` (keeps the current rule that `NA` counts as a distinct value). Keep the legacy `coord_media_duas_etapas()`/`desvio_duas_etapas()` as documentation, as today.
Measured on synthetic data (40k groups, 94 % singletons): 9.69 s → 0.11 s, `identical()` TRUE on lon/lat/desvio.

### 2. `setorderv()` instead of `dplyr::arrange()` — `R/agregacao.R:171–172`
`data.table::setorderv(cnefe_agregado, colunas_agregacao, na.last = TRUE)`. `na.last = TRUE` is required (data.table default puts NA first; `arrange` puts NA last); both are C-locale. Measured 3.77 s → 0.10 s on 2 M rows, `identical()` TRUE.

### 3. Standardise unique strings, not rows — `R/padronizacao.R:63–135, 139, 147, 149, 162`
- Run the title/type merge block (`:63–135`, the `stringr::word()` / `str_replace` logic) on `unique(cnefe[, .(nom_tipo_seglogr, nom_titulo_seglogr, nom_seglogr)])`, then join `nome_logradouro`, `logradouro` back on the three keys.
- Wrap `padronizar_bairros`, `padronizar_ceps`, `padronizar_municipios` (and `padronizar_logradouros`, if still called per row) in `unique()` + `match()`. enderecobr 0.6.1 does not deduplicate internally (checked in source).
Pure per-row functions of the inputs ⇒ identical output. Measured per 2 M rows: `word()` 43 s → ~1 s equivalent; enderecobr calls 1.85/0.54/2.6/0.78 s → 0.25/0.11/0.58/0.07 s. ≈ 8 min off SP's critical path, ≈ 40 CPU-min nationally.
Also add `data.table::setDTthreads(1)` at the top (project convention; the other two target functions already set it).

### 4. Two cheap fixes in `R/identificacao_setor.R`
- `:288–291` — `dplyr::select(code_address, lon, lat) |> dplyr::distinct() |> dplyr::collect()` instead of `collect() |> unique()`. Measured 11.0 s → 1.03 s per 5 M rows (~50 s on SP). The duplicate assertion at `:299` still runs.
- `:85–87` — `dplyr::filter(!in_22) |> dplyr::collect()` instead of the `%in%` anti-join on a collected vector. Measured 1.57 s → 0.07 s per 5 M rows. Assumption: `code_address` unique within the UF — already asserted at `:273`.

## Tier 2 — do with one check each

### 5. Schedule largest UFs first — `_targets.R:82`
Replace `enderecobr::codigos_estados$codigo_estado` (IBGE order; SP = position 20) with a hard-coded size-descending vector: `c(35L,31L,33L,29L,43L,41L,23L,26L,52L,15L,42L,21L,53L,32L,25L,24L,22L,13L,51L,50L,27L,28L,11L,17L,16L,12L,14L)`. Dynamic-branch names hash on value, so per-UF branches should stay valid; **only `tar_outdated()` after the edit settles what reruns** (today everything upstream is outdated anyway, so the change is free). `uniao_agregados` reruns regardless; its output is order-independent (sorts in duckdb). Removes the SP-alone tail at the end of the run. Fixing `ncores` to a literal (comment at `_targets.R:8–10` already says it should be fixed) is a config decision — **not done unless the user says so**.

### 6. Step-4 nearest-tract query — `R/identificacao_setor.R:236–249`
(a) Compute tract boundaries once into their own table; replace `QUALIFY ROW_NUMBER()` with `GROUP BY code_address` + `arg_min(code_tract, (dist, code_tract))` (same tie-break). (b) Exact prefilter: nearest tract by planar `ST_Distance` gives an upper bound U in metres; only score tracts whose bbox passes `ST_DWithin(pt, bbox, 1.05*U/(111195*cos(|lat|+0.5°)))`. Measured 109 s → 47 s (a) and 10× with (b) on 500 pts × 1000 tracts; same `code_sector` in tests. Affects < 1 % of points but is minutes per large município. Check: compare step-4 rows old vs new on one UF with a large município (RJ) before adopting (b); the latitude margin is an assumption.

### 7. Direct `COPY` in `unir_cnefe_agregado()` — `R/uniao_agregados.R:5–7, 48–76`
`COPY (SELECT * FROM read_parquet([...]) ORDER BY ...) TO ...` without materialising `agr` on disk first; `unlink(tmpdb)` in `on.exit`. Add `code_muni` to `order_cols` so the sort key is unique per row (otherwise identity rests on `municipio` being unique within `estado`, unverified). Runs alone at the end, so `SET threads` may use all cores. Verify by md5 against the previous national files only once `agregacao` has been regenerated — i.e. after the next run.

## Deferred (unmeasured or small)
duckdb `threads`/`memory_limit` per worker in `ddbs_create_conn()`; polygons round-trip R→duckdb (`identificacao_setor.R:97–115`); leftover points rewritten per step; dropping unused columns before the case loop; integer codes for string grouping keys; trimming worker `packages=`; shared `cnefe_uf` read target (measure one `ler_cnefe()` first). Revisit after Tier 1 lands and is timed on a real UF.

## Files
- `R/agregacao.R` (items 1, 2) · `R/padronizacao.R` (3) · `R/identificacao_setor.R` (4, 6) · `_targets.R` (5) · `R/uniao_agregados.R` (7)
- `MEMORY.md`: add `[LEARN:perf]` entries (braced `base::mean` vs GForce; `setorderv(na.last=TRUE)` ≡ `arrange`; enderecobr has no internal dedupe); fix the stale note that `identificar_setores()` lacks `setDTthreads(1)` (it has it at `:32`).

## Verification (Tier 1, on AC = 12 and RO = 11; user-approved, including the datalake reads)

Benchmark harness: one R script under a short sandbox root (`%TEMP%/claude/bench`, Windows MAX_PATH), run with `"C:/Program Files/R/R-4.6.1/bin/Rscript.exe"` from the repo root. "Old" = the functions as of `git stash`/`git show HEAD:R/<file>` sourced into a separate environment; "new" = the working tree. Every function is pointed at the sandbox via its `dir_destino`/output-path argument or a patched path, so **`data/` and `_targets/` are never written**. Each run is timed with `system.time()`; one run per UF per version (the functions are deterministic; AC is small, RO ~0.9 M addresses).

1. `tar_validate()` after each edit (DAG only; a `j`-block typo only shows at run time — hence the runs below).
2. **`padronizar_cnefe()` (item 3)** — old vs new on AC and RO, reading the datalake. Compare the written parquet: `arrow::read_parquet()` both, `all.equal()` on the full table after `setorder` on `code_address`, plus md5 of the files. Expect identical content; byte-identity of the file expected but not required (row order is already fixed by the `order()` call).
3. **`identificar_setores()` (item 4)** — old vs new on AC and RO, using the sandbox `padronizacao` output is not needed (it reads the datalake directly). Compare by `code_address`: `code_sector`, `step`, `lon`, `lat`, `dist_metros`, `ajustado`. Expect identical.
4. **`agregar_cnefe()` (items 1–2)** — old vs new on the **new-code** `padronizacao` + `identificacao_setor` sandbox outputs for AC and RO (same input for both versions). md5 of all 12 `part-0.parquet` per UF; must be byte-identical. If any file differs: read both, locate the differing rows and columns, and report — do not paper over.
5. Report: a table per UF × function with old s, new s, speed-up, and the identity verdict; plus the per-case breakdown for `agregar_cnefe()`. Saved as `quality_reports/issues/2026-12-04_optimisation-tier1/README.md` with the harness script next to it.
6. No `tar_make()`. Session log at `quality_reports/session_logs/2026-12-04_optimisation-round2.md`; this plan copied to `quality_reports/plans/2026-12-04_optimisation-round2.md` on approval. `MEMORY.md` gets the `[LEARN:perf]` entries listed under Files only after the measurements confirm them.
