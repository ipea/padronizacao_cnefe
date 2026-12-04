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
