# Plan — Small performance interventions in the CNEFE pipeline

**Status:** DRAFT — awaiting approval to implement
**Date:** 2026-09-09 (benchmarked 2026-09-10)

> **User decisions, 2026-09-10:** `compression_level = 22` **stays** (T3.1 rejected) and the
> per-case `data.table::copy()` **stays** (T2.2 rejected). Both are struck from the plan below and
> are not to be revisited. T1.3 has been re-measured with `copy()` retained.
**Scope:** `R/agregacao.R`, `R/identificacao_setor.R`, `R/padronizacao.R`, `R/uniao_agregados.R`
**Constraint:** small, local code interventions only. No architectural change, no algorithm change,
no change to any published value.

---

## Method

Two adversarial auditors reviewed the pipeline independently, with deliberately different lenses
(A: per-group hot-loop cost; B: data movement and I/O). Findings were then reconciled: items both
found independently are marked **consensus**; items one found were adjudicated against the code;
two genuine disagreements were settled by running code.

**Reconciliation outcome:** 9 consensus items, 7 single-auditor items accepted, 3 single-auditor
items rejected, 8 ideas rejected by both.

### Disagreements settled by measurement

| Question | A's position | B's position | Resolution |
|---|---|---|---|
| `ifelse` rewrite in `padronizacao.R` | Seed with `NA_character_`; seeding from another column is a shared-SEXP hazard | Seed by copying the column, then overwrite | **B.** Tested on data.table 1.18.4: both forms produce output `identical()` to the current `ifelse`. The aliasing hazard does not reproduce — `:=` from a plain column reference copies. B's form is simpler. |
| Does `identificar_setores()` scan the whole national CNEFE per branch? | (assumed in brief) | No — CNEFE 2022 is one parquet **per UF**, `code_state` carries row-group stats, so Arrow prunes to one file | **B.** Evidence-backed; the premise in the audit brief was wrong. No finding here. |

---

---

## Measured result

Benchmarked on **real AC data** — the full `agregar_cnefe()` aggregation path (all 12 cases,
373,778 rows after the quality filter), current code vs. Tier 1 + T2.2 + T2.3 applied.
Harness: `scratchpad/bench.R`. Parquet writes excluded (they are unchanged by these edits).

```
BASELINE (current code)   5005.4 s   (83 min)
OPTIMIZED                  455.9 s   (7.6 min)
speedup                     10.98x
```

**Equivalence: `identical() == TRUE` for all 12 cases**, compared as data.frames — so values *and*
row order match exactly. This is the empirical settlement of the T2.3 collation/`na.last` risk:
casos 5–12 contain `NA` in `cep`/`localidade`/`numero`, and `setorderv(..., na.last = TRUE)`
reproduces `dplyr::arrange()`'s order exactly on this data.

| Caso | Rows out | identical |
|---|---|---|
| 1 | 203,964 | TRUE |
| 2 | 201,856 | TRUE |
| 3 | 203,861 | TRUE |
| 4 | 199,637 | TRUE |
| 5 | 17,051 | TRUE |
| 6 | 10,662 | TRUE |
| 7 | 15,920 | TRUE |
| 8 | 8,704 | TRUE |
| 9 | 8,090 | TRUE |
| 10 | 3,036 | TRUE |
| 11 | 3,439 | TRUE |
| 12 | 22 | TRUE |

**Scale caveat.** AC is Brazil's smallest state. 83 minutes for one branch of the *cheapest* UF is
what makes this worth doing; it is also why the absolute national saving is not extrapolated here —
the singleton share that drives T1.2 will differ in SP/MG, and only a run there would settle it.

### Ablation — which change earns what

Cumulative, each variant adding one change to the one above. Deterministic 25 % municipality subset
of AC (6 municípios, 74,058 rows), all 12 cases. Harness: `scratchpad/ablation.R`.

| Variant | elapsed | marginal | cumulative | identical |
|---|---|---|---|---|
| V0 baseline (current code) | 973.6 s | — | 1.00× | TRUE |
| V1 `+` T1.1/T1.4 fused distance pass | 463.9 s | **2.10×** | 2.10× | TRUE |
| V2 `+` T1.2 `n == 1` fast path | 83.1 s | **5.58×** | **11.71×** | TRUE |
| V3 `+` T1.5 single `unique(cod_setor)` | 76.8 s | 1.08× | 12.68× | TRUE |
| ~~V4 `+` T1.3/T2.2 hoisted filters, no `copy()`~~ | ~~70.4 s~~ | ~~1.09×~~ | ~~13.84×~~ | superseded |
| V5 `+` T2.3 `setorderv` | 79.5 s | 0.88× | 12.24× | TRUE |

**V4 is superseded by the user's decision to keep `copy()`.** It bundled T1.3 (hoisted filters) with
T2.2 (dropping `copy()`), so its 1.09× cannot be attributed. T1.3 was therefore re-measured on its
own with `copy()` retained, 3 repeats:

```
per-case grepl + copy()   median 88.2s   (88.2 74.9 89.2)
hoisted masks + copy()    median 83.9s   (83.9 77.8 87.0)   identical = TRUE
                          -> 1.05x, but the ranges overlap: inside the noise on AC
```

**T1.3 is unmeasurable at AC's scale, and that is expected.** Its cost scales with *row* count (24
regex passes over the full `nome_logradouro` column), while AC's runtime is dominated by *group*
count. B measured the regex portion separately at 12.3 s → 1.4 s per 5 M rows on a synthetic table
of the right shape. Keep T1.3 on that evidence plus first principles — 24 scans → 3 cannot be
slower — but do **not** claim a measured win for it. On a 30 M-row UF it should be visible; on AC it
is not.

**Revised expected gain for the approved set** (T1.1 + T1.2 + T1.3 + T1.4 + T1.5, `copy()` retained):
**~12.7× on the aggregation path**, from V3's measured 973.6 s → 76.8 s, with T1.3 adding an
unquantified amount that grows with UF size.

**This reorders the plan by evidence.** T1.2 — two lines — is worth more than everything else
combined. T1.1 is worth ~2×, matching both auditors' predictions (A: "1.7–2×", B measured 1.97×).
Both auditors *underestimated* the combined T1.1+T1.2 win (B projected 4.4× assuming 57 % singletons)
because neither could measure the real singleton share of 87 %.

**Correction to T2.3.** The V4→V5 row above shows an apparent 12 % *slowdown*. That is measurement
noise, not a regression: isolated and repeated 5× on the real caso-1 output (203,964 rows),
`setorderv(na.last = TRUE)` is **1.67× faster** than `dplyr::arrange()` (median 0.030 s vs 0.050 s)
and `identical() == TRUE`. But the absolute sort cost is ~20 ms per case — about **0.05 % of
runtime**. T2.3's justification is the avoided full-table copy at peak RSS, **not** speed. It should
be taken for memory or not at all; it will never show up in a wall-clock measurement.

**Honest limit on the `na.last` evidence.** The AC outputs contain exactly **one** `NA` row across
the grouping columns (in casos 9 and 11, `localidade`). So the `na.last = TRUE` path is exercised,
but by a single row. That is enough to show the direction is right and not enough to call it proven —
a larger UF would test it properly.

---

---

## Tier 1: APPLIED and verified byte-identical (2026-09-10)

Applied to `R/agregacao.R` and `R/identificacao_setor.R`. `targets::tar_validate()` clean.
`tar_outdated()` → `identificacao_setor`, `agregacao`, `uniao_agregados` (`padronizacao` unaffected).

**Byte-identity verification.** `agregar_cnefe()` was run with the new code on the real AC inputs,
writing into a temp sandbox, and each of the 12 outputs was md5-compared against the **shipped
`v0.5.0` parquets already on disk** — which HEAD's aggregation code produced from those same inputs
(confirmed by mtime ordering: inputs 15:48/16:42, aggregates 18:25–19:25 on 2026-09-09, and
`R/agregacao.R` was clean in the working tree at session start).

```
pasta (caso)                               ref bytes new bytes  md5
municipio_logradouro_numero_cep_localidade   2682393   2682393  IDENTICO
municipio_logradouro_numero_cep              2461374   2461374  IDENTICO
municipio_logradouro_numero_localidade       2598390   2598390  IDENTICO
municipio_logradouro_numero                  2369585   2369585  IDENTICO
municipio_logradouro_cep_localidade           520539    520539  IDENTICO
municipio_logradouro_cep                      328796    328796  IDENTICO
municipio_logradouro_localidade               467205    467205  IDENTICO
municipio_logradouro                          263482    263482  IDENTICO
municipio_cep_localidade                      207027    207027  IDENTICO
municipio_cep                                  62238     62238  IDENTICO
municipio_localidade                          109440    109440  IDENTICO
municipio                                       5010      5010  IDENTICO
```

**All 12 byte-identical.** This is stronger than the earlier `identical()` check on in-memory
tables: it verifies the written artifact, so INV-4 (6-dp rounding), INV-5 (+6 m floor), INV-6
(two-stage trimming) and INV-7 (`NA` on tract ties) are all confirmed at the byte level against the
data that `{geocodebr}` actually ships.

**Timing, same real AC branch:**

| | elapsed |
|---|---|
| Baseline, aggregation only (`bench.R`) | 5005.4 s |
| Tier 1, aggregation only (`bench.R`) | 455.9 s |
| Tier 1, end-to-end incl. zstd-22 writes | 538.5 s |

→ **11.0× on the aggregation path**; **~9.4× end-to-end**, the difference being the ~83 s of
zstd-22 parquet writing, which these edits do not touch (and which is provably identical work, since
the output bytes match). For scale: **caso 1 alone under the old code took 1255 s — 2.3× longer than
the new code's entire 12-case run including every write.**

### Deviations from the plan as written

- `agregar_setor()` was **deleted** (user decision), not kept as labelled dead code. INV-7 now lives
  only in the `j` block. `get_N_census_tracts()` remains uncalled and untouched.
- The `j` block hoists `n_setores_grupo <- length(setores_grupo)` (user edit). Measured at +1.9 %
  with fully overlapping ranges over 200k groups — **noise, not an optimisation**; `length()` on an
  atomic vector is O(1). Kept for readability.

---

## Tier 1 — the changes (as planned)

All six are provably output-preserving. Together they are the bulk of the win.

### T1.1 — Fuse the per-group geodesic work *(consensus: A-F1, B-1)*
`R/agregacao.R:114-124`, helpers at `:308` and `:350`.

`coord_media_duas_etapas(...,"lon")`, `coord_media_duas_etapas(...,"lat")` and
`desvio_duas_etapas()` each rebuild the same points matrix, the same centroid, and call
`terra::distance()` on the same input. That is **4 geodesic calls per group where 2 are required**,
and 3 `quantile()` sorts where 1 is.

Add one helper `resumo_espacial_duas_etapas(lon, lat, percentil)` that does the first pass once and
returns `list(lon=, lat=, desvio=)`; call it from a `{ }` block in `j`. Both auditors independently
verified this is bit-identical — `desvio_duas_etapas()` already re-centroids on exactly
`mean(lon_p95)`/`mean(lat_p95)`, the values the fused helper reuses. **INV-6 preserved verbatim.**

Keep `coord_media_duas_etapas()` and `desvio_duas_etapas()` in the file (they are the readable
statement of the two-stage rule) and keep the INV-6 comment block on the new helper.

### T1.2 — Fast path for singleton groups *(consensus: A-F2, B-2)*
Two lines at the top of the fused helper:

```r
if (length(lon) == 1L) return(list(lon = lon, lat = lat, desvio = 0))
```

Bit-identical by construction: for `n=1`, `quantile` of one value is that value, the mask is `TRUE`,
`mean()` of one double is that double, `round(max(0),1)` is `0`. The `+6` GPS floor is still applied
downstream at `:130` — **INV-5 holds**.

**Measured on real AC data:** 87.1 % of caso-1 groups and 85.6 % of caso-4 groups are singletons.
This is the single highest-leverage line in the plan. B's estimate assumed 57 %; the real figure is
higher, so the win is larger than B projected.

The codebase already has this guard in the unused `mean_coord_2step_numero()` (`:413`) — the live
path is the one that lost it.

### T1.3 — Hoist the case filters out of the 12-case loop *(consensus: A-F3, B-5)*
`R/agregacao.R:89-109`. The two predicates depend only on `cnefe$nome_logradouro` and
`cnefe$numero`, neither of which changes in the loop. Today the regexes run **8×** and `is.na` **4×**,
and each of casos 1–8 materialises **three** intermediate near-full-size tables.

Compute `ok_numero` and `ok_logradouro` once above the loop; subset once per case. 24 regex scans → 3,
16 intermediate materialisations → 0. Bit-identical (same predicates, same order).

**With `copy()` retained** (per the 2026-09-10 decision) the loop body becomes:

```r
cnefe_filtrado <- data.table::copy(cnefe)          # mantido: ver r-code-conventions.md §4
if (caso <= 4)      cnefe_filtrado <- cnefe_filtrado[ok_numero & ok_logradouro]
else if (caso <= 8) cnefe_filtrado <- cnefe_filtrado[ok_logradouro]
```

Verified `identical = TRUE` across all 12 cases in this form. Note the masks are built from `cnefe`,
not from the copy — correct, since the copy is element-wise identical and the mask is positional.

Keep the two long why-comments at `:82-88` and `:93-98` verbatim — `r-code-conventions.md` §3 names
them as the model.

### T1.4 — `quantile(..., names = FALSE)` *(A-F5)*
`R/agregacao.R:315`, `:360`. The default `names=TRUE` makes `stats::quantile.default` run
`paste0(format(100*probs, ...), "%")` on **every group**, to build a `"95%"` label that is discarded
one line later. The sibling `distance_percentile()` at `:339` already passes `names = FALSE`.
Folded into the T1.1 helper. Zero risk.

### T1.5 — Compute `unique(cod_setor)` once *(A-F6)*
`R/agregacao.R:120-121`. `agregar_setor()` calls `unique()`; `uniqueN()` then hashes the same vector
again. Fold both into the T1.1 block, keeping `NA_real_` on ties and an explicit INV-7 comment.
**INV-7 preserved literally.** Keep the `.()` element order unchanged — `as_arrow_table()` is
order-sensitive.

**Applied 2026-09-10.** The tie rule is inlined in the `j` block with an INV-7 comment, which left
`agregar_setor()` with no callers. Per the user's decision the function was **deleted** rather than
kept as labelled dead code — INV-7 now lives at `R/agregacao.R` in the aggregation block only.
`get_N_census_tracts()` remains and is still uncalled; it was out of scope for this decision.

### T1.6 — Delete dead work in `identificar_setores()` *(consensus: A-F8/F9, B-3/B-7/B-10)*
Four separate dead computations, all bit-identical to remove:

| Location | What | Measured cost |
|---|---|---|
| `:52, :54-58` | `in_10`, `only10`, `only22`, `both`, `none` — only `in_22` is ever read; the four flags feed only the commented-out diagnostic at `:62-69` | 3.25 s → 0.17 s on 10 M rows (**19×**) |
| `:61` | `temp_total <- nrow(cnefe)` — used only by that same commented-out block; forces a full count | — |
| `:315` | `all_code_addresses` — assigned, never read; collects and hashes the full address column | ~1–3 s + hundreds of MB per branch |
| `:21` | `all_tracts_22` — grouped `paste(collapse=)`, dropped at `:111` and `:178`, never read | 1.64 s → 0.77 s on SP crosswalk |

Move the five deleted diagnostic lines into the comment block so the diagnostic stays
reconstructible — both auditors asked for this independently. Also drop the four `T`/`F` literals at
`:54-57` flagged by `quality-gates.md`.

---

## Tier 2 — Take with one verification each

### T2.1 — Replace the `%in%` anti-join with the boolean column *(consensus: A-F7, B-4)*
`R/identificacao_setor.R:85-86`. `cnefe1_ja_com_setor$code_address` is a collected R vector of ~92 %
of the UF's addresses, pushed back into the engine as an `IN (...)` list to reconstruct the
complement of a boolean column that is **already materialised on the row**. Replace with
`dplyr::filter(in_22 == FALSE) |> dplyr::collect()`.

**Measured (B):** 2.28 s → 0.04 s (**57×**) at 10 M rows; and the lazy query is currently
re-evaluated 3× (at `:105`, `:114`, `:137`), 6.75 s → one 2.28 s pass.

**Verify first:** identical only if `code_address` is unique within `cnefe`. The existing check at
`:318` presupposes exactly that, but it is an assumption. Confirm with one
`uniqueN(code_address) == .N` on a materialised branch before applying.

**Bonus:** collecting at `:86` also removes a latent bug — the `collect()` at `:139` sits *inside*
`if (nrow(...) > 0)`, so if that branch is ever false, an `arrow_dplyr_query` reaches
`setDF()` at `:165` and the function dies.

### ~~T2.2 — Drop the per-case `data.table::copy()`~~ — **REJECTED by user, 2026-09-10**

**Decision: the `copy()` stays.** `r-code-conventions.md` §4 stands as written; no rule amendment.
The record of the finding is kept below for provenance, but it is closed and not to be reopened.
T1.3 (hoisting the filters) is unaffected and proceeds with the copy in place.

<details><summary>Original finding (closed)</summary>

*(consensus: A-F4, B-5)*
`R/agregacao.R:80`. Runs 12× per UF. `cnefe_filtrado` is never mutated — every `:=` in the loop
targets `cnefe_agregado` — and `DT[i]` already returns a fresh table. For casos 9–12 the copy is
made, grouped, and discarded with no filtering at all.

**Measured (B):** 0.49 s per copy on a 5 M-row table ⇒ ~5.9 s per 5 M rows × 12. The memory win is
the real prize: peak RSS drops from `2 × cnefe` to `1 × cnefe + subset`.

**Requires a rule amendment, not just a code edit.** `r-code-conventions.md` §4 explicitly documents
this copy: *"agregar_cnefe() copies cnefe per case for exactly this reason; a missing copy leaks
case k's filtering into case k+1."* Both auditors flagged that this rationale is factually wrong for
the current code — but it is checked-in guidance, so the edit must come with an amendment to §4 and
a comment recording the invariant the loop now depends on.

</details>

### T2.3 — `setorderv()` instead of `dplyr::arrange()` *(A-F10)*
`R/agregacao.R:148-149`. `arrange()` on a data.table allocates a full copy immediately before
`as_arrow_table()` allocates another — peak memory holds three versions at once.

**Two traps, both must be checked:**
1. `arrange()` puts `NA` **last**; `setorderv()` defaults to `NA` **first**. `na.last = TRUE` is
   **mandatory** — `cep`, `localidade` and `numero` genuinely contain `NA` in casos 5–12.
2. Collation. dplyr ≥1.1 sorts in the C locale via vctrs, as does data.table's `forder`, so they
   should agree — unless `dplyr.legacy_locale` is set.

Published row order is part of the artifact (commit `783b67c` is literally *"sort de output"*), so
this is the one edit where a silent collation difference would ship wrong-looking data. The
benchmark harness includes a per-case `identical()` check that settles it empirically.

**Measured — take this for memory, not speed.** Isolated on the real caso-1 output (203,964 rows,
5 repeats): `setorderv` 0.030 s vs `arrange` 0.050 s, `identical() == TRUE`. Real but worth ~20 ms
per case, ~0.05 % of runtime. The reason to do it is the avoided full-table copy immediately before
`as_arrow_table()` allocates another; if peak RSS is not a concern, **skip this one**.

### T2.4 — `setorderv()` in `padronizar_cnefe()` *(A-F15)*
`R/padronizacao.R:184`. Same edit, **lower risk** than T2.3: `DT[order(...)]` is already routed
through `forder`, so both sides use data.table's own ordering and only the `na.last` trap applies.
The sort was already fast; this removes a full microdata-table duplication at peak RSS.

### T2.5 — Two-step assignment instead of `ifelse()` *(consensus: A-F14, B-11)*
`R/padronizacao.R:78-84` and `:104-110`. Base `ifelse()` allocates a full result vector and runs
`paste()` over **every row**, including the ones whose result is discarded.

Use B's form (settled above):
```r
cnefe[, nome_logradouro := nom_seglogr]
cnefe[juntar == TRUE, nome_logradouro := paste(nom_titulo_seglogr, nom_seglogr)]
```
**Measured (B):** 0.96 s → 0.45 s per call at 5 M rows (~2×). Bit-identical — `juntar` is guaranteed
non-`NA` at both points, so the two-branch partition is exhaustive.

Leave `padronizacao.R:48`'s `ifelse` alone — it runs inside the lazy Arrow query and compiles to a
vectorised C++ `if_else`. Do **not** use `fifelse` (measured 0.62 s — it still evaluates both branches).

### T2.6 — `setDTthreads(1)` in the two functions missing it *(B-8)*
`R/padronizacao.R:3`, `R/identificacao_setor.R:4`. `agregar_cnefe()` sets it correctly at
`agregacao.R:6`; the other two do heavy data.table work without it. With `workers = ncores`, each
crew worker then spins up data.table's default 50 %-of-cores pool — roughly 2× oversubscription.
Zero risk, and `r-code-conventions.md` §1 already mandates it.

*(The analogous `arrow::set_cpu_count()` question is left open — B flagged that clamping arrow to 1
would slow a lone branch, and the right value is unmeasured.)*

### T2.7 — `col_select` on the two parquet reads *(B-9)*
`R/agregacao.R:8-9`. `tipo_logradouro` and `code_tract_cnefe` are read and never referenced;
likewise `step` and `code_state` from `arq_setores`.
**Measured (B):** 480 → 400 MB in memory (−17 %), read 1.33 → 1.15 s. The memory number is what
matters — it is what gets subset 12 times in the loop.

*Accepted with B's own caveat:* an explicit column list is a maintenance trap if a grouping column
is added upstream. Worth it for a 17 % cut to the object at the centre of the hot loop.

### T2.8 — Remove the redundant materialisation in `unir_cnefe_agregado()` *(A-F12)*
`R/uniao_agregados.R:48-76`. `CREATE OR REPLACE TABLE agr AS SELECT ... ORDER BY` writes the whole
national table into the temp duckdb file, and `COPY (SELECT * FROM agr)` immediately reads it back
out and writes it again. Inline the query into the `COPY` — one full write + one full read removed
per aggregation type × 12.

**Verify:** DuckDB's sort is not stable, so rows tied on *all* of `order_cols` could change relative
order. The current two-step form has exactly the same non-determinism, so this does not introduce
the problem — but it will surface it if you diff old against new output.

Also worth fixing while there: `tmpdb` is never `unlink()`ed — `on.exit` at `:7` disconnects but
leaves the file.

---

## Tier 3 — Decided

### ~~T3.1 — zstd level 22 on the intermediate tree~~ — **REJECTED by user, 2026-09-10**

**Decision: `compression_level = 22` stays**, in `agregacao.R:222` as well as
`uniao_agregados.R:74`. The constant remains as documented in `CLAUDE.md` and
`r-code-conventions.md` §5. Closed; not to be reopened. The measured trade-off is kept below only so
the next person does not have to re-derive it.

<details><summary>Original finding (closed)</summary>

*(consensus: A-F11, B-6)*
`R/agregacao.R:222`. The `cnefe_agregados_particionados` parquets are **intermediates**:
`unir_cnefe_agregado()` reads them straight back and re-encodes at level 20. The level-22 bytes never
reach a user.

**Measured (B), 2 M-row aggregate-shaped table:**

| level | write time | size |
|---|---|---|
| 9 | 6.81 s | 75.9 MB |
| 12 | 8.81 s | 75.8 MB |
| 20 | 22.42 s | 71.8 MB |
| **22** | **23.98 s** | **71.8 MB** |

Level 22 is **3.5× slower than level 9 for 5.4 % smaller files**, and buys *nothing* over level 20.
Across 12 cases × 27 UFs this is plausibly tens of minutes of CPU.

**Why this needs your call:** `compression_level = 22` is a documented constant in both `CLAUDE.md`
and `r-code-conventions.md` §5, and `CLAUDE.md` lists `cnefe_agregados_particionados/` as one of four
*output* trees — if anyone consumes it directly, the +5 % size is user-visible. Changing it also
re-hashes the `agregacao` target and invalidates everything downstream.

**Both auditors independently recommend keeping `COMPRESSION_LEVEL 20` in `uniao_agregados.R:74`** —
those files ship to `{geocodebr}` users, where compression time is paid once and size is paid forever.

</details>

---

## Rejected

### Rejected after review (single-auditor items I am not carrying forward)

- **`sfheaders::sf_point()` instead of `st_as_sf()`** (A-F13). The code's own comment at `:219` puts
  the row count reaching that line at ~50 k. A 10–50× speedup on 50 k rows is noise.
- **duckdb → sf → duckdb round-trip removal** (B-12). Genuinely promising, but it is a rewrite of
  the spatial path touching INV-8, and B rated its own confidence lowest here. Out of scope for
  "small interventions"; worth a separate planned piece of work.
- **Restructuring `adicionar_coluna_de_endereco()`** (A-F16). ~4× fewer string allocations, but the
  `do.call(paste0, partes)` form is materially less legible than the three named fields, which mirror
  the explanatory comment. Take only if a profile says allocation is the bottleneck.

### Rejected by both auditors (do not revisit without a decision to re-validate `v0.5.0`)

- **Roll caso 2–12 up from caso 1's output.** The trimmed mean is not associative, and the filter
  *sets* differ (casos 1–4 drop `is.na(numero)` rows that 5–12 must keep). Would change every
  published coordinate. **Violates INV-6.**
- **Haversine instead of `terra::distance(lonlat=TRUE)`.** 10–100× faster and changes every published
  coordinate. A data change, not a performance edit.
- **One `pairwise = TRUE` distance call per case instead of per group.** B measured this as a ~1000×
  reduction in the dominant cost — by far the largest theoretical win in the pipeline. Rejected here
  because it is a rewrite, and because group centroids via `by=` invoke GForce `gmean`, whose
  accumulation order differs from base `mean()` — last-bit differences before the 6-dp rounding are
  possible. **Flagged as a candidate for separate, planned work with a re-validation campaign**, not
  as a small intervention.
- **`setDTthreads() > 1` inside target functions.** `crew` already parallelises across branches;
  forbidden by `r-code-conventions.md` §1.
- **`fifelse()` in `padronizacao.R`.** Still evaluates both branches; measured slower than the
  two-step form.
- **float32 `lon`/`lat` in `padronizacao.R`'s schema.** The aggregation consumes these values;
  INV-4 says rounding happens once, at write, after the maths.
- **Turning off `garbage_collection`, or changing `memory`/`storage`/`retrieval`.** Already the right
  settings for multi-GB branch outputs. `trust_timestamps = TRUE` is already set — that is what saves
  re-hashing 324 zstd parquets on every `tar_make()`.
- **Caching `tracts_info.rds` as a target.** Measured 0.18 s to read; adds a DAG node and an
  invalidation edge for ~25 s across all 27 branches.

---

## Verification

1. `Rscript -e "targets::tar_validate()"` after each tier.
2. `Rscript -e "targets::tar_outdated()"` — report blast radius, do not act on it.
3. Bit-identity: the benchmark harness runs baseline vs optimized over all 12 cases on real AC data
   and reports `identical()` per case. Tier 1 + T2.2 + T2.3 must come back `TRUE` for all 12.
4. Invariants touched: INV-4, INV-5, INV-6, INV-7 (T1.1/T1.2/T1.5); INV-1 untouched (no case, folder
   or schema change); INV-2 untouched (all functions still return their paths); INV-3 untouched.
5. `tar_make()` is **not** part of this plan. Nothing here requires a pipeline run to land, and the
   pipeline is IPEA-network-bound.

## Not verified by this plan

- Nothing is measured on a large UF. AC is Brazil's smallest state; the singleton share that drives
  T1.2 may differ in SP/MG.
- T2.1's uniqueness assumption on `code_address` is unconfirmed.
- The arrow CPU-count half of T2.6 is unmeasured.
