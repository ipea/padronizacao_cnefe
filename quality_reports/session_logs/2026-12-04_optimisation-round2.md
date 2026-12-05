# Session log — 2026-12-04 — optimisation round 2 (Tier 1)

**Plan:** `quality_reports/plans/2026-12-04_optimisation-round2.md` (APPROVED, Tier 1 only)

## Goal
Cut wall-clock of the next 27-UF run without changing any written value. Three parallel reviewers
(aggregation / tract identification / standardisation + orchestration) → adversarial prune → Tier 1.

## Decisions
- User: implement **Tier 1 only** (items 1–4). Tier 2 (UF order, step-4 query, direct COPY) and
  `ncores` untouched.
- Verification = old code vs new code on **AC and RO** in a sandbox (`%TEMP%/claude/bench`), both
  versions on the same input; md5-vs-v0.5.0 is dead for `agregacao` (inputs changed).
- Per-group `quantile()` kept as base R (only on multi-point groups) — no hand-rolled type-7.
- `base::mean` inside `{}` in every `by=` to defeat GForce `gmean` (1-ULP drift that survives
  `round(,6)` + float cast).

## Log
- Snapshot of pre-edit `R/agregacao.R`, `R/padronizacao.R`, `R/identificacao_setor.R` saved to
  `%TEMP%/claude/bench/old/` (working tree, not HEAD — the latter two had uncommitted edits).
- `identificacao_setor.R`: `filter(!in_22)` replaces the `%in%` anti-join; `distinct()` moved into
  arrow before `collect()`.
- `padronizacao.R`: title/type merge + enderecobr calls on unique values (`chaves_logr`, `padronizar_unicos()`); `setDTthreads(1)` added.
- `agregacao.R`: `agregar_grupos()` + `resumo_espacial_vetorizado()` replace the per-group j-block; `setorderv(na.last=TRUE)` replaces `arrange`. Synthetic test (60k rows, 40k groups): identical, 45.4 s → 0.9 s.
- `tar_validate()` clean. Harness: `%TEMP%/claude/bench/harness.R` (cwd = sandbox, renv 4.6 lib on `.libPaths()`).
- Gotcha: Bash heredocs in this tool drop one backslash level (`"\S+"` → `"\S+"`); fixed by Edit.
- Results AC/RO: `padronizar_cnefe()` 13.4→6.0 s (AC), 30.1→8.9 s (RO); `identificar_setores()` 14.2→16.7 s (AC), 16.8→15.3 s (RO) — noise-level, datalake/duckdb dominated. Outputs **byte-identical** (md5) for both functions, both UFs.
- `agregar_cnefe()` old vs new on the same (new-code) inputs: AC 537.6 → 73.3 s (7.3×), RO 1542.7 → 165.8 s (9.3×); 12/12 parquets md5-identical per UF.
- Report + harness copied to `quality_reports/issues/2026-12-04_optimisation-tier1/`. MEMORY.md: 3 `[LEARN:perf]` + 1 `[LEARN:env]` added, stale `setDTthreads` note fixed. Plan marked COMPLETED.
- `tar_outdated()`: padronizacao, identificacao_setor, agregacao, uniao_agregados (unchanged from before the session). No `tar_make()` run. Not committed.

## Open
- Tier 2 items (UF order, step-4 query, direct COPY) — not started, by decision.
- User asked to test haversine vs `terra::distance()` in the aggregation (AC): 73.3 → 67.7 s only, and all 12 parquets change (`desvio_metros` +0.3 % systematic, trim-set flips move lon/lat on ~0.5–1 % of rows). Not adopted; details in the issue README.
- RJ test (user request): agregar_cnefe terra 1229 s vs asin haversine 942 s (−23 %); 64 / 11.3 M rows change desvio_metros by > 200 m, none in caso 1. Recorded in the issue README; no code changed.
- User: **adopt haversine.** `distancia_haversine()` in `R/agregacao.R` replaces terra in `resumo_espacial_vetorizado()`; CLAUDE.md constants row, INV-8 text, MEMORY `[LEARN:domain]` added. tar_validate clean. AC sandbox run 68.6 s; vs atan2 form 118 rows (2-point groups, ULP knife-edge) differ ≤ 8.3 m. Flagged the n = 2 trim knife-edge as a possible future rule. Not committed.
- Commits on new branch `dev_optimization`: f0119bb (pending issue-#28 state, from the bench/old snapshots) and 3469195 (Tier 1 + haversine). Thumbs.db and the plan-mode plan copy left untracked.
- Item 5 implemented in `_targets.R` (size-descending `codigo_uf`); tar_validate clean. Uncommitted.
- Item 6 measured on RJ: 75 step-4 points, current query 1.0 s, alternatives 0.3 / 0.1 s, identical results. Not worth adopting. User's conditional full `tar_make()` not launched — asked.
- User: **"Yes, run tar_make"** → full `tar_make()` launched 21:37 from the repo root (R 4.6.1, `full_run/run_tar_make.R`), baseline `tar_meta` saved first. Keep-awake request denied by the classifier; told the user.
- Run finished 23:23: 83 completed / 3 skipped / 0 errors, **wall-clock 1 h 44 min**. `agregacao` Σ 162 128 → 17 164 s (9.4×; SP 10.7 h → 1.1 h), `padronizacao` 2.3×, `identificacao_setor` 1.07×, `uniao_agregados` unchanged (item 7 open). Read-back of caso 1 RJ: schema, 6 dp (float32-correct test), +6 floor, cod_setor/n_setor rule all OK. Recorded in the issue README (`full_run/`). Still uncommitted: `_targets.R` item 5, Tier 2 docs, full_run folder.
- User asked for before/after wall-clock. Before reconstructed from `meta_before.csv` times: 15.5 h minimum (run ended 12-04 09:22; first padronizacao branch done 12-03 18:08), up to 22.5 h if the 10:52 `versao_dados` was the same run. After 1 h 44 min → ≈ 9–13×. Recorded in README + MEMORY (`full_run/duration_before.R`).
- User: compare v0.5.5 [read as v0.5.0 — the only v0.5.x on disk] vs v0.6.0 national tables, rows and desvio_metros, BR + by UF. Done with duckdb (`compare_versions/`): rows +0.46 % casos 1–4, all RO (+89 %, re-release), other UFs ±≤ 30 rows; desvio median unchanged everywhere, mean +0.2–1.5 % (haversine); 1.3 % of caso-1 rows changed desvio > 0.05 m, 617 up > 50 m. Recorded in the issue README.
- Item 7 implemented in `R/uniao_agregados.R` (direct COPY, all cores, code_muni in sort key; user confirmed no homonymous municípios within a UF). tar_validate clean. Sandbox benchmark 1 546 → 1 114 s (−28 %). md5 differs (+0.03 % bytes, from the direct-COPY writer path only, isolated by `item7/isolate_bytes.R`); content identical in rows, order, row groups, stats (`item7/check_content.R`). Harness gotcha: Windows backslash path pasted into R source → `\U` escape error; use forward slashes. Uncommitted.
- /ship review (gh not signed in → review only): 5 findings. User asked to explain 2 (small-n trim collapse) and 1 (filter(!in_22) vs code_address anti-join). User: **implement 1 (no trimming below 20)** → `n_minimo_aparo = 20L` in `resumo_espacial_vetorizado()`; synthetic check OK; tar_validate clean; CLAUDE.md constants, INV-6, MEMORY, README updated. Findings 1, 3, 4, 5 not acted on. Uncommitted.
- User: **apply findings 1, 3, 4, 5**. identificar_setores(): n_distinct(code_address) == n assertion in arrow before step 1. download_historico_setores(): always returns only the parquet; no longer deletes the xlsx on a read error (message tells how). CLAUDE.md lines 56/65 updated for the literal codigo_uf. tar_validate clean. Uncommitted.
