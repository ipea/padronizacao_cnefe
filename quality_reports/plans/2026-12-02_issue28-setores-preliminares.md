# Plan — issue #28: chave preliminar de 2022 no crosswalk de setores

**Status:** COMPLETED — 2026-12-02 (Phase A done; Phase B implemented with the containment variant, steps renumbered 1–4; before/after on AC, RO, SE in `quality_reports/issues/2026-12-02_setores-preliminares-2022/depois/`; `tar_make(names = identificacao_setor)` run 2026-12-03 with R 4.6.1, 27/27 UFs; agregacao not run)
**Issues:** ipeaGIT/padronizacao_cnefe#28 (códigos são preliminares de 2022) e #23 (pontos fora do setor)
**Evidence so far:** `quality_reports/issues/2026-12-02_setores-preliminares-2022/`

## Context

`identificar_setores()` (`R/identificacao_setor.R`) treats CNEFE sector codes absent from the
published 2022 mesh as **2010** codes and resolves them through `data_raw/tracts_info.rds`. Issue
#28 shows, and the 2026-12-02 test on AC/RO/SE confirms, that they are **2022 preliminary** codes
(`GEOCODIGO_2022_PRELIMINAR` in IBGE's `Historico_formacao_Setores_Censitarios_2010_2022.xlsx`):
100 % of them are in that column, 35–59 % in the 2010 column.

The test also showed the switch is nearly correctness-neutral (final tract agreement 99.2–99.7 %).
The residual is a **design choice**: a preliminary code with a single published successor can be
*trusted* (as step 1 trusts a published code) or *checked for containment*. Trusting it moves
~0.3–0.8 % of points (SE: 6 364) from the containing tract to the declared successor, a few metres
away, then snapped to its border. The user asked to **update the issue-#23 analysis first** —
measure how many points fall outside the tract when the assignment keys on the preliminary codes —
and decide the rule with those numbers in hand. The pipeline switch is Phase B and waits for that
decision.

## Phase A — update the #23 analysis with the preliminary key (no pipeline change)

**Goal:** the same tables as `quality_reports/issues/2026-09-10_pontos-fora-do-setor/`
(% outside by `step`, by `nv_geo_coord`, by `nv_geo_coord × origem`, by UF, distance distribution),
but with the sector assigned by the **issue-#28 logic**, nationally (27 UFs — the #23 scale note
shows 5 UFs were not representative).

**Assignment logic measured** (one label per point; this is the issue's proposal, measured, not
yet a design decision):

| step | rule | origem |
|---|---|---|
| 1 | declared code is a published 2022 code → keep | original |
| 2 | declared code is preliminary with **one** published successor → that successor (trusted) | original |
| 3 | preliminary with **N** successors → the successor that **contains** the point, else the **nearest** successor | corrigido |
| 4 | code in neither column → `within` over the UF | corrigido |
| 5 | still unresolved → nearest tract in the município | corrigido |

For step 3 the report separates "contained" from "nearest" — the latter is where the proposal and
today's step 4 disagree, and the number the step-2 decision needs (step 2 trusted → outside rate of
step 2 vs today's 6.54 %; step 3 by nearest → how many and how far).

**Inputs** (read-only): CNEFE via `ipeadatalake::ler_cnefe()` per UF (`code_address, lon, lat,
code_sector` — the declared code is not kept in any pipeline output, so the datalake is the only
source); `nv_geo_coord` from `data/cnefe_padrao_geocodebr/2022/v0.5.0/microdados/estado=XX/`;
mesh from `data/census_tracts_2022.parquet`; crosswalk from the xlsx already downloaded to the
scratchpad (`scratchpad/crosswalk_full.parquet`, built by `02_build_crosswalk.R`).

**Measurement:** reuse `ajustar_pontos_fora_do_setor()` with `dist_max_metros = 1e12`, exactly as
#23 does, against the **original** coordinate, so the two documents are comparable number for
number. Outside = `ajustado == TRUE`; distance = `dist_metros`; log-binned histogram with #23's `BINS`.

**Mechanics:**
- `quality_reports/issues/2026-12-02_setores-preliminares-2022/medir_uf_preliminar.R <uf>` —
  generalises today's `03_compare_uf.R`: assigns by the table above, measures, and writes **one small
  parquet per UF** (`resumo_<uf>.parquet`: counts by `step`, `step3_modo`, `nv_geo_coord`,
  `origem`; `hist_<uf>.parquet`: log-bin counts) plus `comparacao_<uf>.parquet` (per-point
  `step_atual`, `step_novo`, `setor_atual == setor_novo`) so the before/after is in the same pass.
  No raw per-point distances kept; `data/` is never written.
- Run from a subdirectory-started R session (renv caveat, `MEMORY.md`), 27 UFs in the background,
  4 in parallel (16 cores free; each UF is one duckdb + one CNEFE read; SP is the long pole).
  Partial results survive a crash because each UF writes its own files.
- `pontos-fora-do-setor-preliminar.qmd` in the same folder, mirroring #23's sections and adding
  one: **"O que muda em relação à atribuição atual"** — step transition matrix and count of points
  whose final tract changes, split by step-2 (trusted successor) and step-3-nearest. Rendered with
  the Positron quarto binary (`MEMORY.md`); `.md` + `.html` committed like the other issue reports.
- RO: today's `relacao_endereco_setor` has 459 607 rows but the datalake now has 877 585
  `code_address` — the per-point comparison uses the intersection and the report says so.

**Acceptance:** 27/27 UFs; structural controls hold (step 4 `within` → 0 % outside, step-3
"contained" → 0 % outside, step 5 → 100 %); totals by `nv_geo_coord` equal #23's denominators
(same CNEFE) or the difference is explained by the RO vintage; the report states the step-2
outside rate and the step-3-nearest count nationally — the two numbers the decision needs.

**Then stop and decide** (user): step 2 trusted vs containment-checked. Phase B is written for
both; the choice flips one block.

## Phase B — the switch in the pipeline (after the decision)

Defaults, unless told otherwise:

- **New target `historico_setores`** (`R/download_historico_setores.R`): `curl::curl_download()`
  of the IBGE xlsx (83 MB, national) to `./data_raw/Historico_formacao_Setores_Censitarios_2010_2022.xlsx`
  (gitignored: `data_raw/*.xlsx`), `readxl::read_excel(col_types = "text")`, keep
  `code_tract_2022`, `code_tract_2022_preliminar`, `code_tract_2010` **as numeric** (the
  pipeline coerces `code_sector` to numeric; 15-digit codes are exact in double — a character
  crosswalk would silently match nothing), `unique()`, `arrow::write_parquet()` to
  `./data_raw/crosswalk_setores_2010_2022.parquet` (committed, mirroring `tracts_info.rds`;
  accepted byte churn on re-runs). Returns both paths (`format = "file"`, INV-2, INV-3). Retry
  loop like `download_census_tracts()`. `cli::cli_progress_step()`.
- **`readxl`** added to renv with a targeted `renv::record("readxl")`/`renv::snapshot()` (the
  lockfile's library is incomplete — do not let snapshot touch other packages). Added to
  `packages` in `_targets.R`.
- **`tracts_info.rds` stays** for `area_km2_2022` in `agregar_cnefe()` (`R/agregacao.R:12`).
- **`identificar_setores(codigo_uf, census_tracts_2022, historico_setores, dir_destino = "./data/relacao_endereco_setor/2022")`**:
  - `cross_walk` from the parquet, filtered by UF: `code_tract_2022_preliminar → code_tract_2022`,
    `one_to_n` = distinct successors per preliminary code. All `2010` references and the
    "códigos de 2010" comments go.
  - Step 1 unchanged.
  - **Steps 2–3 become one candidate block** in duckdb: points whose code is preliminary join
    their candidate successors (`CAST(... AS BIGINT)` both sides, as `ajustar_pontos_fora_do_setor()`
    does); `QUALIFY ROW_NUMBER() OVER (PARTITION BY code_address ORDER BY ST_Within(...) DESC, ST_Distance(...)) = 1`;
    label `step = 2` when `one_to_n == 1`, `step = 3` otherwise.
    - *Trusted variant:* step-2 rows are kept regardless of containment; step-3 rows kept only if
      contained (else fall through).
    - *Containment variant:* both kept only if contained.
    The step-2 `one_to_one` `stop()` and the step-3 `nrow ==` `stop()` are removed — fall-through
    is now expected; the final `nrow(cnefe_setores_corrigidos) == nrow(cnefe)` check stays.
  - Steps 4, 5 and `ajustar_pontos_fora_do_setor()` untouched (its dissolve-by-`code_tract`
    comment remains true: the preliminary join also multiplies `setores` rows).
  - `dir_destino` lets the before/after test write to `quality_reports/issues/.../depois/` without
    touching `data/` or needing a backup/restore; the target passes nothing and keeps the default.
- `_targets.R`: new target (`deployment = "main"`), `identificacao_setor` command gains the new
  argument. `CLAUDE.md` pipeline table: one new row, step description "preliminar 2022". README
  deferred to the national-run PR.

**Order:** renv → download function, run once from a subdirectory session, read back the parquet
(468 097 distinct `code_tract_2022`, 452 338 preliminary codes, all present in
`census_tracts_2022.parquet`) → `identificar_setores()` rewrite → `_targets.R`, `.gitignore`,
`CLAUDE.md` → before/after on AC, RO, SE into `depois/` → `r-reviewer` → report. **No national
`tar_make`**; it is a separately approved step.

**Verification:**
- `targets::tar_validate()`; `tar_outdated()` lists `historico_setores`, all `identificacao_setor`
  branches, `agregacao`, `uniao_agregados` and nothing else.
- Each of the 3 UF runs completes with no internal `stop()` firing; `nrow == distinct code_address`
  in today's CNEFE for that UF (RO: 877 585, not the old parquet).
- Before/after per `code_address`: (a) count of changed final `code_sector` — ≈ 0 under the
  containment variant, ≈ the Phase-A step-2-outside count under the trusted variant, every change
  explained by the containment test old vs new; (b) total `ajustado` and total rejected not higher
  than before (trusted variant: `ajustado` rises by exactly the step-2-outside count — state it);
  (c) `step` transition matrix: only 3→2, 4→2, 4→3 allowed; any increase into 4 or 5 is a bug;
  (d) step-5 count per UF unchanged (AC 0, RO 0, SE 0).
- Read-back of one rewritten parquet: same columns as today, `step ∈ 1:5`, no `NA code_address`.

## Out of scope

- The RO row-count discrepancy (CNEFE vintage) — reported in Phase A, not fixed.
- Replacing `tracts_info.rds` for `area_km2`.
- Running the pipeline nationally, re-aggregating, publishing, posting to GitHub (`gh` is not
  authenticated here — the user posts the rendered `.md`).

## Outcome (2026-12-02)

- Decision: containment variant, and the user collapsed the sequence to **4 steps**: 1 published
  code; 2 preliminary code → successor that covers the point (`ST_CoveredBy`); 3 `within` on the
  UF; 4 nearest in the município. No "nearest successor" step.
- Implemented: `R/download_historico_setores.R` (target `historico_setores`),
  `identificar_setores(codigo_uf, census_tracts_2022, historico_setores, dir_destino)`,
  `_targets.R` (+ `curl`, `readxl`), `.gitignore` (`data_raw/*.xlsx`), `renv.lock`
  (`readxl` 1.5.0 + cellranger, rematch, progress, crayon, hms via `renv::record()`),
  `CLAUDE.md` table. Crosswalk parquet: 487 708 rows, 468 097 published, 452 338 preliminary,
  all published codes in the mesh and vice versa.
- `tar_validate()` clean; `tar_outdated()` = `historico_setores`, `identificacao_setor`,
  `agregacao`, `uniao_agregados` (as planned).
- Before/after (AC, RO, SE): same columns; `nrow == distinct code_address` (RO 877 585 — new CNEFE
  vintage); steps 1–3 only (step 4 empty in all three); rejected 59/83/2 vs 59/84/2 before.
  **The acceptance criterion "≈ 0 changed tracts" was wrong**: the containment variant changes
  578 / 1 068 / 7 121 tracts (0,15 / 0,23 / 0,60 %), all of them points that old steps 2–3
  (trusted 2010 crosswalk, nearest 2010 successor) had left *outside* their tract and that the
  `within` now places inside one; old step 4 → new step 3 never changes a tract; `ajustado`
  falls by 578 / 1 067 / 7 121 (one of RO's 1 068 was previously rejected, not ajustado; rejected
  84 → 83). This is an improvement, not drift.
