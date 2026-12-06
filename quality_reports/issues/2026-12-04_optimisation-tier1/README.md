# Optimisation round 2 — Tier 1, measured on AC and RO (2026-12-04)

**Plan:** `quality_reports/plans/2026-12-04_optimisation-round2.md` · **Code:** `R/agregacao.R`,
`R/padronizacao.R`, `R/identificacao_setor.R` (working tree) · **Baseline ("old"):** the same three
files as they were before this session's edits (snapshot, not HEAD — two of them already carried
uncommitted work from issue #28).

## Method

`harness.R` runs each target function for one UF with the working directory set to a sandbox
(`%TEMP%/claude/bench/run_<old|new>/`), so `data/` and `_targets/` are never written. Both versions
read the datalake for `padronizar_cnefe()` and `identificar_setores()`. For `agregar_cnefe()` **both
versions read the new-code outputs** of the two upstream functions, so the md5 comparison isolates
the aggregation code. One run per cell; the pipeline is deterministic. `compare.R` md5-compares every
written parquet and `identical()`-compares the tables read back. Machine: Windows Server 2022,
16 cores (one process at a time, `setDTthreads(1)`), R 4.6.1, renv library.

## Results — wall-clock (s) and identity

| UF | Function | Old | New | Speed-up | Output |
|---|---|---:|---:|---:|---|
| AC (373 843 addr.) | `padronizar_cnefe()` | 13.4 | 6.0 | 2.2× | byte-identical |
| AC | `identificar_setores()` | 14.2 | 16.7 | 0.85× (noise) | byte-identical |
| AC | `agregar_cnefe()` (12 casos) | 537.6 | 73.3 | **7.3×** | 12/12 byte-identical |
| RO (877 585 addr.) | `padronizar_cnefe()` | 30.1 | 8.9 | 3.4× | byte-identical |
| RO | `identificar_setores()` | 16.8 | 15.3 | 1.1× (noise) | byte-identical |
| RO | `agregar_cnefe()` (12 casos) | 1542.7 | 165.8 | **9.3×** | 12/12 byte-identical |

Per-function total for one UF (the critical path of a `map(codigo_uf)` branch chain):
AC 565 s → 96 s (5.9×); RO 1590 s → 190 s (8.4×). The ratio grows with UF size because the
aggregation's share grows — SP should see more than RO.

### `agregar_cnefe()` per caso (s)

| Caso | AC old | AC new | RO old | RO new |
|---|---:|---:|---:|---:|
| 1 `municipio_logradouro_numero_cep_localidade` | 85.9 | 12.0 | 270.3 | 33.4 |
| 2 `municipio_logradouro_numero_cep` | 85.6 | 13.4 | 289.2 | 29.0 |
| 3 `municipio_logradouro_numero_localidade` | 89.4 | 13.5 | 301.6 | 31.9 |
| 4 `municipio_logradouro_numero` | 93.9 | 11.7 | 301.7 | 28.6 |
| 5 `municipio_logradouro_cep_localidade` | 45.9 | 3.7 | 83.4 | 6.8 |
| 6 `municipio_logradouro_cep` | 27.8 | 2.4 | 75.4 | 5.1 |
| 7 `municipio_logradouro_localidade` | 37.9 | 3.2 | 82.5 | 5.4 |
| 8 `municipio_logradouro` | 25.1 | 2.3 | 47.8 | 4.8 |
| 9 `municipio_cep_localidade` | 21.2 | 1.9 | 40.3 | 4.4 |
| 10 `municipio_cep` | 12.2 | 2.2 | 32.6 | 4.5 |
| 11 `municipio_localidade` | 7.4 | 1.8 | 9.8 | 3.4 |
| 12 `municipio` | 1.8 | 2.1 | 3.5 | 3.9 |

What remains in the new code's casos 1–4 (~12 s AC, ~30 s RO) is grouping over ~200k/480k
groups plus the zstd-22 parquet write; caso 12 is write-bound and unchanged.

## What changed (all identical-by-construction, confirmed by md5 above)

1. **`agregacao.R`** — `agregar_grupos()` + `resumo_espacial_vetorizado()`: one
   `terra::distance(pairwise = TRUE)` per stage for all multi-point groups instead of two calls per
   group; singletons bypass; `base::mean()` inside `{}` (GForce `gmean` changes written floats);
   per-group `quantile()` only for n > 1; `cod_setor`/`n_setor` via `unique()` on `(gid, cod_setor)`.
   `setorderv(na.last = TRUE)` replaces `dplyr::arrange()`.
2. **`padronizacao.R`** — the title/type merge (`stringr::word()`, ~20 µs/row) runs on unique
   `(tipo, titulo, nome, nwords_titulo)` combinations and is joined back; enderecobr calls go through
   `padronizar_unicos()` (unique + `match()`); `setDTthreads(1)` added.
3. **`identificacao_setor.R`** — `filter(!in_22)` instead of the `%in%` anti-join on a collected
   vector; `distinct()` in arrow before `collect()`. Timing effect is within noise at AC/RO size
   (datalake read + duckdb spatial dominate); the gain scales with rows and was measured at ~1 min
   for SP-sized tables on synthetic data.

## Not verified here

- No `tar_make()` was run; `tar_outdated()` still lists `padronizacao`, `identificacao_setor`,
  `agregacao`, `uniao_agregados` (as before this session — all already outdated by the v0.6.0 bump).
- SP-scale timings are extrapolations. `uniao_agregados` untouched.

## Files

`harness.R` (runner), `compare.R` (md5 + table identity), `synth_test.R` (synthetic identity test of
`agregar_grupos()` vs the old j-block: identical, 45.4 s → 0.9 s), `tempos.csv` (raw timings).

## Follow-up — haversine instead of `terra::distance()` (AC, 2026-12-04)

Tested on request (`hav_test.R`, sandbox `run_hav`, same inputs as `run_new`; only the two distance
calls in `resumo_espacial_vetorizado()` swapped for the SO `dt.haversine`, r = 6 378 137).

- **Speed:** distance call alone on 373 843 pairs: terra 0.44 s → haversine 0.15 s. Full
  `agregar_cnefe()` AC: 73.3 s → 67.7 s (−8 %). The pairwise terra call is no longer the bottleneck.
- **Results change — 12/12 parquets differ.** Haversine on a sphere of the equatorial radius vs
  terra's WGS84 geodesic: median +0.32 %, range −0.01 % … +0.66 %, up to 3.3 m on AC pairs. After
  `round(, 1)` this flips `desvio_metros` in most multi-point groups (e.g. 10 690 / 17 040 rows in
  caso 5); 0.5–1 % of rows also change `lon`/`lat`, because a point near the 95th-percentile cut
  switches side and the trimmed centroid moves (max `desvio_metros` difference 1 997.7 m in casos 5/7).
  `n_casos` identical everywhere.
- **Decision:** not adopted — a 5 s/UF gain is not worth breaking identity with the current output
  and the geodesic definition of `desvio_metros`.

### `geosphere` variants (`geo_test.R`, AC pairs n = 373 843, geosphere 1.6.8 in a scratch library — not in renv)

| call | s | vs terra |
|---|---:|---|
| `terra::distance(pairwise = TRUE)` | 0.58 | — |
| `dt.haversine` (SO formula) | 0.16 | ≤ 3.3 m, changes outputs (above) |
| `geosphere::distHaversine` | 0.44 | `identical()` to `dt.haversine` — same sphere, same results, slower |
| `geosphere::distGeo` | 1.47 | **`identical()` to terra** (both WGS84 Karney geodesic) — but 2.5× slower |

`distHaversine` is the same formula as the SO snippet (r = 6 378 137), so it inherits the same
result changes with none of the speed gain. `distGeo` is the only drop-in that keeps byte-identity,
and it is slower than terra. terra stays.

### asin-form haversine (`hav2_test.R`, same AC pairs, median of 5)

terra 0.50 s | atan2 haversine 0.14 s | asin haversine 0.09 s. The asin form is the same spherical
distance as the atan2 form (max difference 1.4e-9 m — floating-point only) and therefore the same
+0.32 % median / 3.3 m max deviation from terra's geodesic, with the same output changes. Saves
~0.4 s per caso (~5 s per UF) at the cost of identity. Not adopted.

### Size of the `desvio_metros` changes, terra vs haversine (`diff200.R`, AC, all 12 casos)

876 152 rows in total; 51 010 change `desvio_metros` at all; 18 693 by > 1 m; 5 936 by > 10 m;
941 by > 50 m; **105 by > 200 m**; 33 by > 500 m (max 1 997.7 m). The > 200 m cases are
concentrated in casos 9–10 (17 each) and the coarse casos 2–8 (4–15 each); casos 1 and 12 (the
geocodebr-default `numero_cep_localidade` levels) have none above 128.9 m. All large changes are
trim-set flips (a point crossing the 95th-percentile cut), not the 0.3 % scale bias.

### RJ (code 33, 8 887 214 addresses) — terra vs asin haversine (`run_rj.sh`, 2026-12-04)

New-code chain in the sandbox: `padronizar_cnefe()` 51.0 s, `identificar_setores()` 47.0 s,
`agregar_cnefe()` **1229.1 s (terra) vs 941.8 s (haversine), −23 %**. Distance call alone on
8.89 M pairs: 10.2 s vs 2.5 s (×2 per caso ×12 ≈ 185 s of the 287 s saved; the rest is terra's
matrix allocation at this size). One run each; `hav` ran second. Deviation of haversine from the
geodesic on RJ pairs: median +0.26 %, range −0.05 … +0.55 %, max 3.3 m.

`desvio_metros` changes over 11 291 874 output rows (12 casos): 1 074 284 change at all (0.1 m
rounding of the bias); 132 592 > 1 m; 21 129 > 10 m; 2 259 > 50 m; **64 > 200 m**; 14 > 500 m
(max 2 850.7 m, caso 2). Casos 1 and 3 (`numero_cep_localidade`, `numero_localidade`): 0 and 1
rows > 200 m, max 125.3 m / 243.2 m. `lon`/`lat` move on ~1.4 % of rows in casos 1–4 (trim-set
flips); `n_casos` identical everywhere. Same picture as AC: the large changes are knife-edge
flips at the 95th-percentile cut in groups whose dispersion is already hundreds of metres.

## Decision 2026-12-04 — haversine adopted

`R/agregacao.R`: `distancia_haversine()` (asin form, R = 6 378 137 m) replaces both
`terra::distance(pairwise = TRUE)` calls in `resumo_espacial_vetorizado()`. Legacy helpers
(`coord_media_duas_etapas()` etc.) still call terra and remain as documentation. Docs updated:
CLAUDE.md domain-constants table (new row), INV-8 text, MEMORY.md `[LEARN:domain]`.

Verification: `tar_validate()` clean (R 4.6.1); `tar_outdated()` unchanged (padronizacao,
identificacao_setor, agregacao, uniao_agregados). Repo code run on AC in `run_repo`: 68.6 s.
Compared with `run_hav` AC (atan2 form, `diff_forms.R`): 8/12 files differ, but only 118 rows
(0.013 %) in casos 1–4 and ≤ 2 rows elsewhere; max `desvio_metros` change 8.3 m. These are
**two-point groups**: in exact arithmetic both points are equidistant from their midpoint, so
whether the 95th-percentile trim keeps one or both is decided by the last ULP of the distance
formula. This knife-edge pre-dates the change (terra had it too, deterministically); it is a
property of INV-6 on n = 2, worth a future rule (e.g. keep both when n == 2) if the user wants.
The RJ measurement above already used the asin form, i.e. the repo code.

## Tier 2 (2026-12-04, branch `dev_optimization`)

### Item 5 — largest UFs first (`_targets.R`, `codigo_uf`) — implemented
Hard-coded size-descending vector (population 2022 as proxy) replaces the IBGE order; 27 codes,
`setequal()` with `enderecobr::codigos_estados` verified. `tar_validate()` clean; `tar_outdated()`
now also lists `codigo_uf` (value changed) — immaterial, everything downstream was already outdated.
Not measured in isolation: the gain is the removed SP-alone tail, visible only in a full run.

### Item 6 — step-4 nearest-tract query — measured on RJ, **not worth it**
Instrumented copy of `identificar_setores()` (`item6/`), real RJ run in the sandbox (61 s total):
step 4 receives **75 points** (of 8 887 214) against 41 700 tracts, 199 candidate pairs per point.
Current `QUALIFY ROW_NUMBER()` query: **1.0 s**. Alternative (a) boundaries once + `arg_min`:
0.3 s, 75/75 same `code_sector`. Alternative (b) exact planar prefilter + `arg_min`: 0.1 s, 75/75
same. Ceiling of the change is ~1 s per UF; the plan's "minutes per large município" estimate came
from synthetic data with far more step-4 points than the four-step assignment leaves. Dropped.

### Item 7 — direct `COPY` in `unir_cnefe_agregado()` — not started
Can only be verified by md5 against national files after the next full run.

## Full run — `tar_make()` with Tier 1 + Tier 2 (2026-12-04, branch `dev_optimization`, user-approved)

Launched from the repo root with R 4.6.1 via `full_run/run_tar_make.R`; log in `full_run/tar_make.log`,
`tar_meta` snapshots in `full_run/meta_before.csv` (last run with the old code) and
`full_run/meta_after.csv`, comparison script `full_run/compare_meta.R` (output `compare_meta.txt`).
Working tree = commit `3469195` + item 5 (`_targets.R`, uncommitted). 16 cores on the machine,
`ncores = floor(0.40 * freeCores())`.

**Result: 83 targets completed, 3 skipped (`versao_dados`, `census_tracts_2022`, `historico_setores`),
0 errors, wall-clock 1 h 44 min (106.0 min).** All 27 `agregacao` branch names matched the baseline
(dynamic branches hash on the value of `codigo_uf`, so item 5's reordering did not rename them).

| Target | Branches | Σ seconds before | Σ seconds after | Speed-up | Max branch before → after |
|---|---|---|---|---|---|
| `agregacao` | 27 | 162 128 | 17 164 | **9.4×** | 38 497 (SP, 10.7 h) → 3 910 (1.1 h), 9.9× |
| `padronizacao` | 27 | 3 563 | 1 539 | 2.3× | 838 → 311, 2.7× |
| `identificacao_setor` | 27 | 1 416 | 1 321 | 1.07× | 243 → 221 |
| `uniao_agregados` | 1 | 1 497 | 1 546 | 0.97× (unchanged; item 7 not done) | — |
| **Σ CPU, the four targets** | | **168 604 s (46.8 h)** | **21 570 s (6.0 h)** | **7.8×** | |

Per-branch `agregacao` speed-ups range 6.2× – 14.5× (the smaller the UF, the smaller the gain —
fixed costs dominate there).

**Wall-clock before: 15.5 h at minimum (up to 22.5 h).** Not logged, reconstructed from the
`time` column of `meta_before.csv` (`full_run/duration_before.R`): the previous run ended with
`uniao_agregados` at 2026-12-04 09:22; its first `padronizacao` branch completed 2026-12-03 18:08
(max branch 838 s, so launch no later than ~17:54), while `versao_dados` and `historico_setores`
completed at 10:52 the same day. The 7 h gap between those is unexplained by the metadata (slow
datalake reads in the same run, or an earlier partial run), hence the range. Against 1 h 44 min
now, the end-to-end speed-up is **≈ 9–13×**. Output bytes per target are identical before/after
to the GB (2.59 / 2.25 / 2.11 / 2.10 GB).

### Read-back (`verification-protocol.md`), caso 1, `estado=RJ`

- 12 case directories on disk (INV-1); national tables: 12 parquets, 2.10 GB, written 23:03–23:22.
- Schema matches `schema_cnefe` (`logradouro`/`endereco_completo` `large_string`, `cep` string,
  `code_muni` int32, `cod_setor` int64, `lon`/`lat`/`desvio_metros` float).
- 2 657 168 rows; `numero` never NA (caso 1 filter).
- `lon`/`lat`: `float32(round(x, 6)) == x` for every row (INV-4; a plain `x * 1e6` integrality test
  is **not** valid on float32 — it fails by construction, max residual 5e-7).
- `min(desvio_metros) = 6` (INV-5); 449 698 of 1 178 322 multi-point groups above the floor.
- `cod_setor` NA ⇔ `n_setor > 1`: 0 violations either way (INV-7).

Not verified: content identity with the previous `versao_dados` (inputs changed: RO re-release,
new tract step, haversine) — by design, see "Decision 2026-12-04".

## v0.5.0 vs v0.6.0 — national tables (2026-12-05, user request)

Script `compare_versions/compare_v050_v060.R` (duckdb over `data/cnefe_final_agregado_geocodebr/2022/`),
full output in `compare_versions/resultado.txt`, per-state CSVs alongside. v0.5.0 = shipped release
(Sep 2026, old code); v0.6.0 = this run. Three input changes separate them: the RO re-release, the
4-step tract assignment, and haversine. Rows are paired on the grouping key of each caso.

**Rows.** Casos 1–4: +0.46 % nationally (caso 1: 50 225 509 → 50 454 983). **All of it is RO**
(+89 %, 256 670 → 486 291 caso-1 rows — the re-released extract). Every other UF moves by
≤ 30 rows (SP −13, SC +24, RR −17 …): the coordinate-quality filter keeps levels 5–6 only in tracts
≤ 0.1 km², so a different tract assignment changes a handful of kept points. Casos 5–11: +0.26 to
+0.36 %, same pattern; caso 12 (`municipio`): 5 570 rows, unchanged.

**`desvio_metros`.** Median identical in every caso and every UF (6.0 m in casos 1–4). Mean
+0.2–1.5 % (caso 1: 8.1 → 8.2 m; caso 8: 795.5 → 807.3 m), p95 +0 to +1.2 % — the haversine +0.3 %
plus RO. Among paired rows, 1.3 % of caso-1 rows (661 675 / 50.2 M) changed `desvio_metros` by more
than 0.05 m, with median change 0.0 m; in casos 5–11, 55–75 % of rows changed, median +0.1 to
+0.7 m (the +0.3 % becomes visible once `desvio` is in the tens of metres). Large moves are rare:
caso 1 has 617 rows up by > 50 m and 51 down; caso 4 has 17 324 up / 204 down (trim knife-edge and
RO/tract effects, as in the AC/RJ analysis above). Share of groups above the 6 m floor unchanged to
3 dp (caso 1: 5.9 %).

**Other.** `cod_setor` NA share slightly up (caso 1: 0.98 % → 1.03 %) — the new tract step assigns
more groups to > 1 tract. `n_casos` changed on 642 paired caso-1 rows. Rows only in v0.5.0: 310
(caso 1); only in v0.6.0: 229 784, of which 229 622 are RO.

Bottom line: outside RO, v0.6.0 is the same table with `desvio_metros` ~0.3 % larger on multi-point
groups, as the haversine decision predicted.

## Item 7 — direct `COPY` in `unir_cnefe_agregado()` — implemented and benchmarked (2026-12-05)

`R/uniao_agregados.R`: (1) one `COPY (SELECT … FROM read_parquet([…]) ORDER BY …) TO …` per caso,
no `CREATE TABLE agr` in an on-disk `.duckdb` file (in-memory connection, explicit `temp_directory`
for sort spill, removed in `on.exit`); (2) `SET threads TO parallelly::availableCores()` — the
target runs alone at the end; (3) `code_muni` after `municipio` in the sort key (the user confirmed
there are no homonymous municípios within a UF, so the order is unchanged; the key is now unique
per row). `tar_validate()` clean.

**Benchmark** (`item7/bench_item7.R`, sandbox, inputs = the v0.6.0 per-UF parquets, reference =
the national files the 2026-12-04 run wrote; output `item7/resultado.txt`):

| Caso | Before (run, 6 threads) | After (sandbox, 16 threads) | Gain |
|---|---|---|---|
| `municipio_logradouro_numero_cep_localidade` | 6 m 33 s | 5 m 00 s | −24 % |
| `municipio_logradouro_numero_localidade` | 6 m 05 s | 4 m 23 s | −28 % |
| `municipio_logradouro_numero_cep` | 5 m 17 s | 3 m 34 s | −33 % |
| `municipio_logradouro_numero` | 4 m 48 s | 3 m 16 s | −32 % |
| 8 small casos (Σ) | 3 m 02 s | 2 m 12 s | −27 % |
| **Total** | **1 546 s (25 m 46 s)** | **1 114 s (18 m 34 s)** | **−28 %** |

The two changes (direct COPY, thread count) are not separated in this number; the floor is the
zstd-20 encoding of the string columns.

**Identity.** md5 differs on all 12 files, by +0.03 % bytes. `item7/check_content.R` shows the
content is identical: same row count, same rows in the same position (`file_row_number` join, 0
differing rows), `EXCEPT ALL` empty both ways, same number of row groups (1 … 411) and same
122 880-row groups, same encodings, same column statistics. `item7/isolate_bytes.R` isolates the
cause: the byte change comes **only** from the direct `COPY` path (every column chunk a few bytes
larger — 212 → 219 B for `estado`); threads (6/16), db on disk vs memory and the `code_muni` key
change nothing, and the old path reproduces the reference md5 exactly. Deterministic across runs.
Likely a page-layout detail of duckdb's streaming parquet writer; harmless for readers, but it
means **md5 can no longer be used to compare national files across the two code paths** — use
`check_content.R`.

## Decision 2026-12-05 — no trimming in groups of ≤ 20 points (`n_minimo_aparo`)

Raised by the `/ship` review of `dev_optimization`. The type-7 quantile at 0.95 is strictly below
the maximum distance whenever `(n − 1) × 0.95` is not an integer — every n except 21, 41, … — so
`dist <= limite` always dropped the farthest point of small groups, outlier or not. For n = 2 the
two distances to the arithmetic centroid differ by fractions of a millimetre whenever lat and lon
both differ (the metre length of a degree of longitude changes with latitude), so the group
collapsed onto one of the two addresses with `desvio_metros = 0 + 6`. On RJ caso 1 (v0.6.0 as run):

| n_casos | groups | desvio = 6 m | share |
|---|---|---|---|
| 2 | 568 965 | 565 848 | 99.5 % |
| 3 | 253 822 | 74 242 | 29.2 % |
| 4 | 128 439 | 27 090 | 21.1 % |
| 5–8 | 151 472 | 32 828 | 18–27 % |

Pre-existing: the legacy `coord_media_duas_etapas()` has the same rule and v0.5.0 shows the same
median. User decision: **trim only when n > 20** (one point is 5 % of 20). Implemented as the
`n_minimo_aparo = 20L` argument of `resumo_espacial_vetorizado()`: `limite = Inf` for groups at or
below the threshold, quantile cutoff above it; the second stage is unchanged. Synthetic check: n =
1, 2, 3, 20 keep every point (centroid and radius equal the untrimmed values), n = 21 and 25 are
trimmed. `tar_validate()` clean. Documented in CLAUDE.md (two constants rows), INV-6, MEMORY.
Effect on outputs: every multi-point group with n ≤ 20 whose farthest point was unique changes
`lon`/`lat` and gains `desvio_metros` — roughly half of all multi-point rows; `agregacao` (27
branches) and `uniao_agregados` are outdated. Not run.

## Decision 2026-12-05 — `desvio_metros` as `int32` with `ceiling()` (issue #26)

`schema_cnefe`: `desvio_metros = arrow::int32()`. `resumo_espacial_vetorizado()` returns
`as.integer(ceiling(max distance))` (singletons `0L`), `agregar_cnefe()` adds `6L`. `ceiling()` over
`round()` so the declared radius never falls below the real one (INV-5/INV-6 "radius covering the
retained points"); the two differ by at most 1 m per row. Storage: measured on RJ caso 1 the column
goes 1.0 → 0.7 MB (−1.3 % of the file — float32 and int32 are both 4 bytes, only compression
improves); the gain is coherence with the 6 m GPS floor and an integer type for `{geocodebr}`.

**Sandbox run on AC** (`int32/run_ac.R`, `int32/sum_ac.R`, output `int32/resultado_ac.txt`) — this
is the first run with the INV-6 minimum-n rule **and** the int32 change together, against the
v0.6.0 inputs already in `data/`: 83.7 s for the 12 casos; caso 1 has the same 203 952 rows,
schema `int32`, `min(desvio_metros) = 6`. 21 857 rows (10.7 %) change `desvio_metros` and 21 547
(10.6 %) change `lon`/`lat` — the groups with 2 ≤ n ≤ 20 that are no longer trimmed. By group
size (caso 1, AC):

| n_casos | groups | desvio = 6 before → after | median before → after | mean before → after |
|---|---|---|---|---|
| 1 | 177 653 | 177 653 → 177 653 | 6 → 6 | 6.0 → 6.0 |
| 2 | 18 707 | 18 595 → 2 108 | 6 → 10 | 6.0 → 89.0 |
| 3 | 3 425 | 1 168 → 469 | 7.4 → 13 | 39.8 → 174.6 |
| 4 | 1 452 | 737 → 480 | 6 → 12 | 62.7 → 143.3 |
| 5–20 | 2 646 | ~55 % → ~40 % | mostly 6 → 7–26 | +20–60 % |
| 21 (trimmed) | 69 | 31 → 31 | 8.5 → 9 | 130.3 → 130.5 |

The 2-point groups are the headline: 99.4 % reported 6 m before, 11 % after; the median pair is
now 10 m (two fixes ~8 m apart). The jump in means (89 m for pairs) is the previously hidden
dispersion: pairs of the same address hundreds of metres apart were being published as a single
6 m point. 78 rows with n ≤ 20 have a *smaller* radius than before (the old trimmed re-centroid
could sit farther from its retained points than the full-group centroid does); none with n > 20.
Caso-1 AC file size 2.68 → 2.72 MB (more distinct values).

## Full run on `main` after PR #29 (2026-12-05, commit `e941cc9`, user-approved)

Launched 21:30 from the repo root with R 4.6.1; log `full_run/tar_make_main_2026-12-05.log`,
read-back script `full_run/readback_main.R`. Outdated at launch: `historico_setores`,
`identificacao_setor` (27), `agregacao` (27), `uniao_agregados`; `padronizacao` was current and
skipped, so this wall-clock is **not** comparable with the 1 h 44 min of the 2026-12-04 run.

**Result: 56 completed, 30 skipped, 0 errors, wall-clock 1 h 8 min 40 s.** `historico_setores`
1 m 13 s; `identificacao_setor` Σ 19 m 24 s; `agregacao` Σ 3 h 37 m (branches in parallel);
`uniao_agregados` 12 m 00 s (was 25 m 46 s on 2026-12-04 — item 7, −53 % in the real run vs −28 %
in the sandbox, since the real run also benefits from the hot cache of the just-written parquets).
The 12 warnings are the "built under R 4.6.2" package notices.

### Read-back (`verification-protocol.md`), caso 1, `estado=AC` + national file

- `tar_meta(fields = error)`: 0 targets with error. 27 `part-0.parquet` under caso 1.
- Schema = `schema_cnefe`: `desvio_metros` **int32** (per-UF and national file), `lon`/`lat` float,
  `cod_setor` int64, `cep` string. 203 952 rows (same as the 2026-12-04 run and the sandbox).
- `desvio_metros` min 6 (INV-5); `lon`/`lat` pass `float32(round(x, 6)) == x` (INV-4).
- INV-7: `cod_setor` is NA for 0 rows with `n_setor == 1` and non-NA for 0 rows with `n_setor > 1`.
- INV-6 visible: among multi-point groups with `n_casos <= 20`, only 16 % have `desvio_metros == 6`
  (under the old trim nearly every 2-point group collapsed to 6).
- National caso 1: 50 454 983 rows.

### v0.5.0 vs v0.6.0, re-run on the final outputs (`compare_versions/`, previous outputs in `run_2026-12-04/`)

Row counts unchanged from the 2026-12-04 comparison (+0.46 % casos 1–4, all RO). What INV-6 + int32
change is the dispersion:

| caso | mean desvio v0.5.0 → v0.6.0 | p95 | share > 6 m | desvio changed (> 0.05 m) | rose > 50 m | fell > 50 m |
|---|---|---|---|---|---|---|
| 1 | 8.1 → 16.1 | 7.2 → 19 | 5.9 % → 19.1 % | 9.6 M / 50.2 M (19 %) | 969 032 (1.9 %) | 11 760 |
| 4 | 34.6 → 91.7 | 7.9 → 27 | 6.6 % → 20.3 % | 9.9 M / 48.9 M | 1 505 406 | 78 372 |
| 8 | 795 → 984 | 3 239 → 4 230 | 82.6 % → 88.4 % | 2.3 M / 2.6 M | 401 453 | 54 638 |
| 12 | 18 975 → 19 073 | 49 971 → 50 214 | 100 % | 5 553 / 5 570 | 1 902 | 77 |

Median `desvio_metros` stays 6 in casos 1–4; median delta on common rows is 0 (casos 1–4) to
1.1–1.5 m (casos 5–10, the ceiling), 3.5 m (caso 11), 30.8 m (caso 12). Caso 1 by UF: mean
SP 6.8 → 9.3, RJ 8.5 → 14.3, AC 7.8 → 18.8, RO 24.0 → 61.6.

**Reading.** The 2026-12-04 comparison (haversine only) changed `desvio` on 1.3 % of caso-1 rows;
now 19 % change, and 1.9 % rise by more than 50 m. This is the intended effect of INV-6: groups of
2–20 points keep their farthest point, so a group with one mis-located point now reports the radius
that covers it instead of silently dropping it. The 11 760 caso-1 rows that *fell* > 50 m are groups
whose trimmed centroid moved: with the farthest point kept, the centroid shifts toward it and the
re-measured radius shrinks. Not a bug; it is what the rule says. Whether 1.9 % of caso-1 addresses
with `desvio > 50 m` is acceptable for `{geocodebr}` is a product decision — flagged, not decided here.
