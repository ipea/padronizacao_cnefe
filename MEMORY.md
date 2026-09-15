# Project Memory — padronizacao_cnefe

Corrections and learned facts that persist across sessions.
When a mistake is corrected, append a `[LEARN:category]` entry below.

Keep this file **under ~200 lines** — it loads into context every session. Entries that stop being
true get deleted, not annotated.

---

## Environment

[LEARN:env] **No Python on this machine.** `python`, `python3` and `py` are all absent from PATH
(Windows Server 2022). Anything that must run as a hook, gate or script has to be bash (Git Bash
is present) or `Rscript` (**R 4.5.1**, verificado 2026-09-14 — não 4.6.0, como este arquivo e o
`CLAUDE.md` afirmaram por engano). The upstream workflow template assumed `python3` for all six
of its hooks and its quality scorer; none of that could ever have run here.

[LEARN:env] **`renv` está ativo na raiz mas a biblioteca está incompleta** — `arrow`,
`data.table`, `duckdb` etc. não estão nela, então `Rscript` rodado da **raiz** falha no `library()`.
Rodar de um **subdiretório** (ex.: `quality_reports/issues/<issue>/`) evita o `.Rprofile` do renv e
usa a biblioteca do usuário, que tem tudo. É assim que os relatórios em `quality_reports/issues/`
são gerados. Scripts desses relatórios acham a raiz subindo até encontrar `_targets.R`.

[LEARN:env] **`quarto` não está no PATH.** Use
`C:\Users\r1701707\AppData\Local\Programs\Positron\resources\app\quarto\bin\quarto.cmd`. O binário
do RStudio está sob `C:\Program Files\...`, e o `quarto.cmd` quebra ao resolver o `deno.exe` em
caminho com espaços ("Permission flags have likely been incorrectly set").

[LEARN:env] Pipeline code lives in **`R/`**, not `scripts/`. The upstream template scoped every
rule to `Slides/**`, `Quarto/**` and `scripts/**/*.R`, so no path-scoped rule fired until the
2026-09-09 rescope.

[LEARN:env] `padronizar_cnefe()` reads CNEFE via `{ipeadatalake}`, which only resolves inside the
IPEA network. The pipeline cannot be run end-to-end outside IPEA — the README says so, and any
reproducibility claim must repeat the caveat.

## Pipeline

[LEARN:pipeline] **Never run `tar_make()` without asking.** It is long-running, reads internal
IPEA data, and overwrites `data/`. The safe default verification is `tar_validate()` (validates
the DAG, runs nothing), followed by `tar_outdated()` to show what a re-run would invalidate.

[LEARN:pipeline] Every target uses `format = "file"`, so each target function must **return the
paths it wrote**. A function that returns the data instead of the path silently breaks target
invalidation.

[LEARN:pipeline] `codigo_uf` is subset in `_targets.R` to a **development subset**, not the full 27
UFs, and `ncores` is likewise hand-set. Both values drift during development (they have been
`[1:10]`/`ncores <- 1` and `[1:5]`/`ncores <- 6L` at different times), and `CLAUDE.md` has gone
stale on them more than once — **read the current values out of `_targets.R`, never out of the
docs**. Do not "fix" either without asking; do not report partial runs as national.

[LEARN:pipeline] The 12 aggregation cases, their output folder names, and `schema_cnefe` are three
views of one fact. The folder name is derived (`colunas_agregacao` minus `estado` and `code_muni`),
so adding or reordering a grouping column silently renames a directory. Cited as INV-1 in
`.claude/rules/content-invariants.md`.

[LEARN:pipeline] `data.table::setDTthreads(1)` inside target functions is deliberate — `crew`
already parallelises across branches, so letting data.table thread too oversubscribes the box.
(`agregar_cnefe()` sets it; `padronizar_cnefe()` and `identificar_setores()` still do **not** —
open item in the Tier 2 list of the 2026-09-09 performance plan.)

[LEARN:decision] 2026-09-10 — **pontos que caem fora do setor atribuído.**
`identificar_setores()` termina chamando `ajustar_pontos_fora_do_setor()`;
`relacao_endereco_setor` ganhou `lon`, `lat`, `dist_metros`, `ajustado`. Decisões do usuário —
**não re-propor**: escopo = **todos** os pontos (o código do setor é autoritativo, inclusive nas
tentativas 1–2, onde vem do próprio CNEFE); **até 1 km** o ponto é deslocado para a borda do
polígono; **acima de 1 km** o ponto **não** é deslocado — a coordenada original é preservada e o
`code_sector` vira **`NA`**, porque deslocar nesse caso inventaria uma localização de aparência
precisa para um setor provavelmente errado. O wiring faz parte da decisão: `agregar_cnefe()` agora lê
`lon`/`lat` de `identificacao_setor`, **não** de `padronizacao`.

[LEARN:pipeline] Medido em RR (2026-09-10), 249 268 pontos: **2,92 %** caem fora do seu setor →
6 323 deslocados (mediana 3,8 m, máximo 994,7 m pelo teto) e **959 com `code_sector = NA`**.
**Todos os 959 vêm da tentativa 1** — o código declarado pelo CNEFE, nunca verificado
geometricamente; as tentativas 2, 3 e 4 dão **zero** rejeições, e a tentativa 4 (join espacial
`within`) dá zero ajustes também, o que é o teste de sanidade do passo. Restringir o escopo às
tentativas 3–5 pegaria só 131 dos 7 282 casos fora do setor.

[LEARN:pipeline] 2026-09-14, nacional (27 UFs) — **os rejeitados do step 1 são código de setor
errado, não coordenada ruim.** Dos 97.948.430 endereços do step 1, 6.104 ficam a mais de 1 km do
setor que declaram. **Todos** caem dentro de algum setor de 2022; o município embutido no código
declarado bate com o do endereço em 6.104/6.104; e em 97,4 % o setor que contém o ponto está no
mesmo distrito e subdistrito do declarado — só os 4 últimos dígitos diferem. 95,6 % têm
`nv_geo_coord == 1` (lift 1,0 contra o CNEFE nacional), então precisão de coordenada não explica.
Níveis 5 e 6 têm lift 40× e 260× — confirmação independente do corte INV-9. **Nível 2 tem zero
rejeições** em 6 M de endereços, sem explicação nos dados. Concentrado: RR tem 415 rejeições por
100 mil (nacional 6,2; DF zero, SP 18 em 21 M), 10 municípios respondem por 25 %, e 31 dos 587
setores têm 100 % dos endereços rejeitados. Relatório e scripts:
`quality_reports/issues/2026-09-14_pontos-rejeitados-step1/`.

[LEARN:pipeline] **O teto de 1 km é política, não uma quebra nos dados.** 9,16 % dos pontos do
step 1 caem fora do seu setor, mas a massa está a menos de 10 m (precisão de borda) e a cauda decai
suavemente: o mesmo corte a 500 m rejeitaria 19.234 endereços, a 2 km rejeitaria 2.214. Qualquer
número citado como "quantos pontos são ruins" precisa vir com o teto ao lado.

[LEARN:pipeline] **`cod_setor = NA` interage com o filtro INV-9.** Sem setor não há `area_km2`, logo
`cnefe[nv_geo_coord <= 4 | (nv_geo_coord %in% 5:6 & area_km2 <= 0.1)]` (`agregacao.R:70`) avalia `NA`
e o `data.table` **descarta** a linha. Em RR isso atinge **212 dos 959** (os de `nv_geo_coord` 5–6);
os outros 747 (`nv_geo_coord <= 4`) sobrevivem e agregam com `cod_setor` `NA`. O descarte é
defensável — coordenada imprecisa **e** setor rejeitado — mas é efeito colateral de propagação de
`NA`, não escolha explícita no código.

[LEARN:env] `duckspatial` **não expõe ponto-mais-próximo** (tem `ddbs_within`, `ddbs_boundary`,
`ddbs_union_agg(by=)`, `ddbs_x`/`ddbs_y`, mas nada de `ST_ClosestPoint`). O snap é SQL duckdb sobre a
mesma conexão. Use `ST_CoveredBy` (ponto na borda conta como dentro) e `ST_Distance_Sphere` (metros;
`ST_Distance` em lon/lat devolveria graus).

## Performance

[LEARN:perf] 2026-09-10 — `agregar_cnefe()`'s hot loop was **11× slower than necessary** for two
reasons, both fixed: (a) `coord_media_duas_etapas(...,"lon")`, `(...,"lat")` and
`desvio_duas_etapas()` each rebuilt the same points matrix and centroid, so `terra::distance()` ran
**4× per group where 2 suffice**; (b) there was no `n == 1` guard. Fused into
`resumo_espacial_duas_etapas()` with a singleton fast path. Measured on real AC data:
5005 s → 456 s on the aggregation path, 12/12 outputs **byte-identical** to the shipped `v0.5.0`
parquets. Plan and full ablation:
`quality_reports/plans/2026-09-09_performance-small-interventions.md`.

[LEARN:perf] **87 % of caso-1 groups are singletons** (real AC data; 85.6 % for caso 4). That single
fact is why the two-line `n == 1` guard is worth 5.6× on its own — more than every other
optimisation in the plan combined. Any future work on the aggregation should be sized against the
group-size distribution first, not against row counts.

[LEARN:perf] `terra::distance()` costs ~660 µs of **fixed per-call overhead** regardless of point
count (measured: 0.0007 s at n=1, 0.0007 s at n=100). With millions of tiny address-level groups the
call is essentially all overhead — which is why call *count*, not vector length, is the lever.

[LEARN:decision] 2026-09-10, user decisions — **do not re-propose these**: `compression_level = 22`
stays (in `agregacao.R` and `uniao_agregados.R` alike), and the per-case `data.table::copy(cnefe)`
in `agregar_cnefe()` stays. Both were measured wins to change (zstd 9 is 3.5× faster for 5 % larger
intermediates; the copy costs ~0.49 s per 5 M rows × 12) and both were declined. `r-code-conventions.md`
§4 therefore stands as written, even though its stated rationale for the copy — that dropping it
would leak case *k*'s filtering into *k+1* — is **factually wrong for the current code** (`DT[i]`
already returns a fresh table and nothing mutates `cnefe_filtrado`).

[LEARN:perf] Rejected as *not* small interventions, but real: one `terra::distance(pairwise = TRUE)`
call per case instead of per group is a ~1000× cut to the dominant cost. It is not bit-identical —
group centroids via `by=` invoke GForce `gmean`, whose accumulation order differs from base `mean()`.
Would need a re-validation campaign against `v0.5.0`. Rolling caso 2–12 up from caso 1 is
**permanently disqualified**: the trimmed mean is not associative and the filter sets differ
(violates INV-6).

[LEARN:perf] Do not micro-optimise O(1) operations. Hoisting `length(x)` out of two call sites in
the aggregation `j` measured +1.9 % with fully overlapping ranges over 200k groups — noise.
`length()` reads the SEXP header; it does not walk the vector.

## Workflow

[LEARN:workflow] Spec-then-plan for complex or ambiguous tasks: clarify with `AskUserQuestion`
(3–5 questions max) → write `quality_reports/specs/YYYY-MM-DD_description.md` with MUST/SHOULD/MAY
and a clarity status (CLEAR / ASSUMED / BLOCKED) → get approval → only then draft the plan.
Catches ambiguity before planning rather than mid-implementation.

[LEARN:workflow] Plans, specs and session logs live **on disk**, not just in conversation — they
are what survives compression and session boundaries. Quality reports are written at merge time only.

[LEARN:workflow] Before compression: MEMORY.md updated, session log current, active plan saved,
open questions written down. The PreCompact hook prints this checklist.

[LEARN:workflow] Two-strikes rule: if the same finding survives two review rounds, stop patching
and escalate to the user — the artifact is the wrong shape, not the wording. Applies to summary
paragraphs (see `.claude/rules/summary-parity.md`) and to contested numeric claims alike.

[LEARN:verification] **Cheapest byte-identity check for an `agregacao` change:** do not re-run a
baseline (83 min for AC alone). Run only the new code into a sandbox and md5-compare against the
`v0.5.0` parquets already under `data/cnefe_agregados_particionados/` — HEAD's code produced them.
First confirm the baseline is valid: aggregate mtimes must be **later** than the
`padronizacao`/`relacao_endereco_setor` inputs, and `git status` must show `R/agregacao.R` clean.
This tests the written artifact, so it covers INV-4, INV-5, INV-6 and INV-7 at once.

[LEARN:verification] `tar_validate()` validates the DAG, **not expression bodies**. A typo inside a
`data.table` `j` block (an undefined variable) passes validation and only fails at run time, on the
first group. Parse-check plus an actual run on one branch is what catches it.

[LEARN:env] **Windows `MAX_PATH` (260 chars) bites the aggregation outputs.** The partition tree
(`data/cnefe_agregados_particionados/2022/<versao>/municipio_logradouro_numero_cep_localidade/estado=XX/part-0.parquet`)
is ~113 chars on its own, so a sandbox rooted in the session scratchpad overflows and
`arrow::write_parquet()` fails with `[Windows error 3] The system cannot find the path specified`
*after* the aggregation has already been computed. Use a short sandbox root
(e.g. `%TEMP%/claude/bench`) for any test that writes this tree.

## Configuration history

[LEARN:config] 2026-09-09 — the repo carried an unmodified fork of
`pedrohcgs/claude-code-my-workflow`, built for a Beamer/Quarto lecture repo. Adapted to this
pipeline: 6 skills, 6 rules and 1 agent deleted; rules rescoped from `scripts/**` to `R/**`;
`CLAUDE.md` and `MEMORY.md` rewritten; the six dead `python3` hooks replaced with two bash ones;
the 80/100 numeric quality score replaced with an explicit checklist, since no scorer exists or
can run here. Plan: `quality_reports/plans/2026-09-09_adapt-workflow-config.md`.

[LEARN:config] Do not reintroduce claims about `quality_score.py`, `check-surface-sync.sh`,
`install-hooks.sh`, `sync_to_docs.sh` or `.githooks/pre-commit`. None of them exist in this repo,
and none could run. Asserting enforcement that does not exist is the failure mode to avoid.
