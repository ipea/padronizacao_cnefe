# Session Log — 2026-09-10 — Performance audit and Tier 1 implementation

**Status:** COMPLETED (Tier 1); Tier 2 not started

## Objective

Find small, local code changes that improve the pipeline's compute efficiency, using two independent
adversarial auditors; reconcile their findings to consensus; produce a single plan; benchmark it;
then apply the approved tier and verify the outputs are byte-identical.

## Changes Made

| File | Change | Reason |
|---|---|---|
| `R/agregacao.R` | New `resumo_espacial_duas_etapas()` fusing the two-stage coordinate/dispersion computation, with an `n == 1` fast path | `terra::distance()` ran 4× per group where 2 suffice; no singleton guard existed |
| `R/agregacao.R` | `j` block rewritten to call the fused helper, compute `unique(cod_setor)` once, and inline the INV-7 tie rule | Removed a redundant hash pass; `quantile(names = FALSE)` folded in |
| `R/agregacao.R` | `ok_numero` / `ok_logradouro` masks hoisted above the 12-case loop | 24 regex scans → 3; 16 intermediate materialisations removed |
| `R/agregacao.R` | `agregar_setor()` deleted | Orphaned after the tie rule was inlined (user decision) |
| `R/identificacao_setor.R` | Removed `in_10` + `only10`/`only22`/`both`/`none`, `temp_total`, `all_tracts_22`, `all_code_addresses`, and a discarded comparison above `stop()` | All dead: only `in_22` is read; the rest fed a commented-out diagnostic. Recipe preserved in comments |
| `quality_reports/plans/2026-09-09_performance-small-interventions.md` | New | The consensus plan, with measurements |
| `MEMORY.md` | `[LEARN:perf]`, `[LEARN:decision]`, `[LEARN:verification]`, `[LEARN:env]` entries; corrected the stale `codigo_uf` entry | Registering this session's durable findings |

**Not applied:** all of Tier 2 and Tier 3.

## Design Decisions

| Decision | Alternatives | Rationale |
|---|---|---|
| Keep `compression_level = 22` | zstd 9 (3.5× faster write, 5 % larger) | User decision. Intermediates are re-encoded at 20 downstream, so the win was real — declined anyway |
| Keep per-case `data.table::copy()` | Drop it (~0.49 s per 5 M rows × 12, plus halved peak RSS) | User decision. `r-code-conventions.md` §4 stands, though its stated rationale is factually wrong for the current code |
| Delete `agregar_setor()` | Keep it as labelled dead code, or call it as `agregar_setor(setores_grupo)` | User decision. INV-7 now lives only in the `j` block, with a comment |
| Keep `n_setores_grupo` hoist | Call `length()` twice | User edit. Measured as noise (+1.9 %, overlapping ranges); kept for readability, not speed |
| Verify against shipped `v0.5.0` parquets | Re-run a HEAD baseline into a sandbox | 83 min cheaper, and stronger evidence — it tests the artifact that actually ships |

## Incremental Work Log

- Two adversarial auditors run in parallel with different lenses (hot-loop cost vs data movement).
  9 consensus findings, 7 single-auditor accepted, 3 rejected, 8 rejected by both.
- Two auditor disagreements settled **by running code**, not argument:
  - A's claimed data.table column-aliasing hazard in the `ifelse` rewrite does not reproduce on
    1.18.4 — both forms are `identical()` to the current output. B's simpler form wins.
  - The audit brief's premise that `identificar_setores()` re-scans the national CNEFE per branch
    is **false**: CNEFE 2022 is one parquet per UF with `code_state` row-group statistics, so Arrow
    prunes to a single file. My premise, disproved by the auditor.
- Group-size profiling on real AC data: 87.1 % of caso-1 groups are singletons.
- Full benchmark: 5005.4 s → 455.9 s (11.0×), `identical() == TRUE` for all 12 cases.
- Ablation isolated each change's marginal contribution; it **reordered the plan** — the two-line
  `n == 1` guard (5.58×) beats the more interesting fused-helper refactor (2.10×).
- First byte-identity harness failed on Windows `MAX_PATH` after 21 min. Replaced with a comparison
  against the on-disk `v0.5.0` parquets.
- Fixed a typo in a user edit (`n_sen_setores_grupotores`) that would have thrown at run time.

## Verification Results

| Check | Result | Status |
|---|---|---|
| `targets::tar_validate()` | clean | PASS |
| All 7 files in `R/` parse | ok | PASS |
| `tar_outdated()` | `identificacao_setor`, `agregacao`, `uniao_agregados` (`padronizacao` unaffected) | reported |
| 12 parquets vs shipped `v0.5.0`, md5 + byte count | 12/12 IDENTICO | PASS |
| Aggregation path, real AC | 5005.4 s → 455.9 s (11.0×) | PASS |
| End-to-end incl. zstd-22 writes | 5088 s → 538.5 s (~9.4×) | PASS |
| No absolute paths introduced in `R/` | none | PASS |
| `format = "file"` targets still return paths | unchanged | PASS |
| INV-4 / INV-5 / INV-6 / INV-7 | confirmed at byte level | PASS |

## What was NOT verified

- **`identificacao_setor.R`'s changes are argued-identical, not measured.** That target needs the
  IPEA network to re-run. The removed columns are provably unread, but no run confirms it.
- **Only AC was tested.** It is Brazil's smallest state. The 87 % singleton share that drives the
  main win will differ in SP/MG.
- **T1.3 (filter hoisting) is unquantified.** Its cost scales with row count, not group count, so
  AC is too small to show it; measured 1.05× with fully overlapping ranges.
- The pipeline was never run via `tar_make()`. The only execution was a sandboxed direct call to
  `agregar_cnefe()`; `data/` was not written to.

## Open Questions / Blockers

- [ ] `CLAUDE.md:64-65` is stale: says `codigo_uf` is `[1:10]` at `_targets.R:72` and `ncores <- 1`
      at `_targets.R:9`; actual is `[1:5]` at line 80 and `ncores <- 6L` at line 11. Left for the
      user — these are their deliberate dev settings.
- [ ] T2.1 (`%in%` → `in_22 == FALSE`) needs one check before applying: is `code_address` unique
      within `cnefe`? The check at `identificacao_setor.R:318` assumes it but does not prove it.
- [ ] `get_N_census_tracts()` (`R/agregacao.R`) is uncalled and unlabelled.
- [ ] `bash.exe.stackdump` is untracked in the repo root.

## Next Steps

- [ ] Decide on Tier 2 (7 items, each with one verification).
- [ ] Consider re-benchmarking on a large UF (SP/MG) to size the national saving.
- [ ] Nothing has been committed.
