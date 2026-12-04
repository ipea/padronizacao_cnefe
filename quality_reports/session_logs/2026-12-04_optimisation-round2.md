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
