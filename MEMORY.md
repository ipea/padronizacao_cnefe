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
All three target functions set it (2026-12-04).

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

[LEARN:data] **Cross-case subset checks must use NULL-safe joins — `localidade` can be `NA`.**
Casos 1–4 are strict subsets of casos 5–8 by construction (`ok_numero & ok_logradouro` ⊂
`ok_logradouro`, `agregacao.R:108`), yet a plain equality anti-join (`a.localidade = b.localidade`)
on `v0.5.0` reports 240 "missing" street–CEP–bairro groups (caso 1 ∖ caso 5) and 234 street–bairro
groups (caso 3 ∖ caso 7). All of them have `localidade IS NULL`; with
`IS NOT DISTINCT FROM` (duckdb) or a data.table join (NA matches NA) both counts are 0. NULL
`localidade` is rare (2,046 rows in caso 1, 1,433 of them SP) and legitimate — e.g. RODOVIA TO-222 /
77850-000 in Muricilândia-TO and AV. ALEXANDRINA BERTOLDI VERCELLINO / 18557-342 in Boituva-SP both
have a NULL-bairro group next to named ones. `cep` and `logradouro` were never NULL in these groups.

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

[LEARN:perf] 2026-12-04 — **aggregation vectorised, byte-identical, 7–9× on AC/RO.** One
`terra::distance(pairwise = TRUE)` per stage for all multi-point groups replaces two calls per group
(`agregar_grupos()` / `resumo_espacial_vetorizado()`). Three things make it byte-identical:
`base::mean()` **inside `{}`** in the `by=` (unbraced `mean` becomes GForce `gmean`, whose
accumulation order flips ~1 in 40k written floats by 1 ULP — survives `round(,6)` + float32);
stable `setorder(gid)` so rows keep their original within-group order; and base `quantile()` per
group only for n > 1 (no hand-rolled type 7). `setorderv(na.last = TRUE)` ≡ `dplyr::arrange()`
(C locale both). Measured `agregar_cnefe()`: AC 538 s → 73 s, RO 1543 s → 166 s, 24/24 parquets
md5-identical. Report: `quality_reports/issues/2026-12-04_optimisation-tier1/`.

[LEARN:domain] 2026-12-04 — **`desvio_metros` is now spherical haversine (R = 6 378 137 m), not
the WGS84 geodesic.** User decision after measuring: `distancia_haversine()` (asin form) replaced
`terra::distance(pairwise = TRUE)` in `resumo_espacial_vetorizado()`; `agregar_cnefe()` RJ
1229 s → 942 s (−23 %), AC −8 %. Haversine over-estimates the geodesic by +0.3 % median, ≤ 3.3 m
on AC/RJ pairs — below the 6 m GPS floor — but after `round(,1)` it changes ~10 % of written
`desvio_metros`, and points on the 95th-percentile knife-edge flip the trim set (RJ: 64 of 11.3 M
rows move > 200 m; caso 1 none > 126 m). So outputs are **not** comparable byte-for-byte with any
pre-2026-12-04 code; identity tests must use the same formula. `geosphere::distGeo` is identical to
terra (and 2.5× slower); `geosphere::distHaversine` is identical to the formula (and 3× slower).
Do not re-propose geodesic distance for speed or "accuracy": the input error dominates.

[LEARN:perf] **enderecobr 0.6.1 does not deduplicate internally** (checked the R source) and
`stringr::word()` costs ~20 µs/row. `padronizar_cnefe()` now runs the title/type merge on unique
`(tipo, titulo, nome, nwords_titulo)` combinations and the `padronizar_*()` calls through
`padronizar_unicos()` (unique + `match()`): 13 → 6 s (AC), 30 → 9 s (RO), byte-identical. Any new
per-row string standardisation should follow the same pattern.

[LEARN:perf] Tier 2 of the 2026-12-04 plan, status: **item 5 done** — `codigo_uf` is a hard-coded
size-descending vector (SP first) so the run no longer ends with SP alone on one worker; the
last full run's `tar_meta` had the SP `agregacao` branch at 38 497 s against 162 128 s total.
**Item 6 dropped** — on RJ step 4 receives 75 points and the current query takes 1.0 s; the
"minutes per município" estimate came from synthetic data, the four-step assignment leaves almost
nothing for step 4. Do not re-propose. **Item 7 done (2026-12-05)** — direct `COPY` in `unir_cnefe_agregado()`, all cores,
`code_muni` in the sort key: 1 546 → 1 114 s (−28 %). duckdb's streaming `COPY (SELECT … FROM
read_parquet) TO` writes bytes that differ from `CREATE TABLE` + `COPY` by ~0.03 % with identical
content, row groups and statistics — **md5 is not a valid identity test across these two writer
paths**; compare content (`item7/check_content.R`). The zstd-20 string encoding is the floor.

[LEARN:perf] Measured effect of Tier 1 + item 5 on the full `tar_make()` (2026-12-04, 16 cores,
`ncores = floor(0.40 * freeCores())`): wall-clock **1 h 44 min**, 0 errors; `agregacao` Σ branch
seconds 162 128 → 17 164 (9.4×, SP 38 497 → 3 910 s), `padronizacao` 2.3×, `identificacao_setor`
1.07×, `uniao_agregados` unchanged (1 546 s — the remaining single-threaded tail, 25 % of the wall
clock). Previous wall-clock, reconstructed from `tar_meta` times: 15.5–22.5 h → end-to-end ≈ 9–13×. Details:
`quality_reports/issues/2026-12-04_optimisation-tier1/README.md`, "Full run". When reading back a
parquet, test 6-dp rounding as `float32(round(x, 6)) == x`, never `x * 1e6` integrality — the
columns are float32.


[LEARN:env] Bash heredocs in the Claude Code tool drop one level of backslash escaping (`"\\S+"`
arrives as `"\S+"`, a parse error in R). Write R files with the Edit/Write tools, not heredocs.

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

[LEARN:pipeline] 2026-12-02 — **os códigos de setor "desconhecidos" do CNEFE são preliminares de
2022, não de 2010** (issue #28; 100 % deles estão em `GEOCODIGO_2022_PRELIMINAR` do xlsx
`Historico_formacao_Setores_Censitarios_2010_2022`, só 35–59 % na coluna de 2010). Trocar a chave
é neutro para o setor final: nacionalmente 0,20 % dos pontos mudariam e em todos eles o setor atual
(step 4, `within`) é o que contém o ponto — a chave preliminar nunca corrige o atual. Medido em
`quality_reports/issues/2026-12-02_setores-preliminares-2022/`. Não re-propor "mais próximo entre
os sucessores" como regra: é exatamente onde a proposta perde.

[LEARN:env] O CNEFE do datalake para **RO** tem 877 585 `code_address` (2026-12-02) contra 459 607
em `padronizacao`/`relacao_endereco_setor`: a versão do CNEFE mudou desde a última execução —
consistente com o arquivo de RO re-divulgado pelo IBGE em junho de 2024 (ver nota de dados do CNEFE). Ao
comparar com saídas antigas, usar a interseção e declarar a diferença.

[LEARN:pipeline] "Trocar a chave para preliminar com contenção deixa os setores finais idênticos" →
errado: a contenção também corrige os pontos que os antigos passos 2–3 (crosswalk 2010 confiado /
mais próximo) deixavam fora do setor (AC 578, RO 1.068, SE 7.121; 0,15–0,60 %). Ao prever o efeito
de uma mudança em `identificar_setores()`, medir antes/depois por `code_address` em 2–3 UFs antes
de afirmar qualquer "idêntico".

[LEARN:env] **O pipeline roda com R 4.6.1 a partir da raiz**, não com o `Rscript` do PATH (4.5.1):
a biblioteca do renv só está completa em `renv/library/windows/R-4.6/`; os workers do crew herdam
o `.Rprofile` da raiz e, em 4.5.1, não acham `arrow`/`readxl`/`targets`. Comando verificado:
`cd <raiz> && "C:/Program Files/R/R-4.6.1/bin/Rscript.exe" -e "targets::tar_make(...)"`.
A nota "renv incompleto, rodar de subdiretório" acima vale para o Rscript 4.5.1 e para scripts
de análise, não para o pipeline.

[LEARN:pipeline] Depois do `identificacao_setor` de 2026-12-02, `tar_outdated()` lista
`agregacao`/`uniao_agregados`. **Não rodar `tar_make()` sem antes decidir**: (a) invalidar
`padronizacao` — RO no datalake tem 877 585 endereços, `padronizacao` tem 459 607, e `agregacao`
faz update-join silencioso; (b) bump de `versao_dados` (ainda "v0.5.0", já taggeado). Baseline
do passo antigo guardado em `data/relacao_endereco_setor/2022_antes_v0.5.0/`.
**Resolvido 2026-12-03** (decisão do usuário): `tar_invalidate(padronizacao)` executado e
`versao_dados` bumped para `"v0.6.0"` em `_targets.R` (sem tag). `tar_outdated()` agora:
`padronizacao`, `agregacao`, `uniao_agregados`, `versao_dados`. O `tar_make()` completo ainda
não foi autorizado — a próxima rodada reprocessa as 27 UFs de `padronizacao` (rede IPEA).

[LEARN:r] Prefixo de código IBGE (UF, município) a partir de um double de 15 dígitos: usar
`x %/% 1e13` / `x %/% 1e8`, nunca `substring(x, 1, k)` — `as.character()` de um double com
≤10 dígitos significativos vira notação científica e o prefixo sai errado.

[LEARN:pipeline] O CNEFE 2022 do datalake (re-divulgação 2024) traz `code_state` e `code_muni`
como string, não int32. `padronizar_cnefe()` converte `code_muni` para integer antes do schema;
qualquer novo leitor de `ler_cnefe()` que precise de inteiros tem de fazer o mesmo cast.

[LEARN:decision] **Issue #10 (logradouros curvos) fechada em 2026-12-03 — manter a média aparada.** Comparação em RJ (casos 6/7, ~115k ruas, desvio ≤ 1.5 km): a média aparada fica a mediana 5 m / p95 50 m do ponto observado mais próximo, 2.1 % das ruas > 100 m fora do traçado, nunca fora de `desvio_metros`. `get_aprox_coord()` (interpolação em `numero`) não é melhor: difere > 30 m em ~46 % das ruas e tem cauda pior (numeração não monotônica). Não reabrir com "usar mediana/interpolação"; os casos ruins do caso 8 são **homônimos** no município, não curvatura.

- `[LEARN:pipeline]` duckdb spatial `ST_Distance_Sphere` em duckdb < 2.0 assumia [LAT, LON]; com
  `ST_Point(lon, lat)` as distâncias saíam com eixos trocados (0,1° de lon a −23° → 11,1 km em vez
  de 10,2 km). duckdb 2.0 exige `SET geometry_always_xy`; `duckspatial::ddbs_create_conn()`
  ≥ 1.4.0 já define `TRUE`. Conexões duckdb abertas sem duckspatial precisam do `SET` explícito.
- `[LEARN:renv]` `renv::update()` aborta inteiro se um pacote com fonte `Git` aponta para
  `https://gitlab.ipea.gov.br/data/ipeadatalake` (sem `.git`, o redirect quebra o refspec). Usar
  `renv::update(exclude = "ipeadatalake")` e instalar à parte com
  `renv::install("git::https://gitlab.ipea.gov.br/data/ipeadatalake.git")`.

- Pipeline v0.6.0 concluído em 2026-12-04 09:21 após 5 tentativas (code_muni string → cast; ST_Distance_Sphere só aceita POINT; roaring no duckdb 2.0.1). `data/**/v0.6.0/` escritos e lidos de volta — ver session log 2026-12-03_auto.md.

[LEARN:domain] INV-6 trimming is applied only to groups with more than `n_minimo_aparo = 20` points
(decision 2026-12-05, `resumo_espacial_vetorizado()`). The type-7 quantile at 0.95 sits below the
maximum distance for every n except 21, 41, …, so trimming small groups always discarded the
farthest point; 2-point groups collapsed onto one of the two addresses with `desvio_metros` 6 m in
99.5 % of RJ caso-1 pairs (568 965 groups). Below 20 points "discard the 5 % farthest" has no
meaning (one point is 5 % of 20). This changes `lon`/`lat`/`desvio_metros` for roughly half of all
multi-point rows relative to v0.5.0/v0.6.0-as-run; do not re-propose trimming small groups, and do
not change the threshold without an explicit decision.

[LEARN:domain] `desvio_metros` is `int32` since 2026-12-05 (issue #26): `as.integer(ceiling(max
distance))` + `6L`, in `resumo_espacial_vetorizado()` and `agregar_cnefe()`; `schema_cnefe` says
`arrow::int32()`. `ceiling()` was chosen over `round()` so the declared radius never falls below the
real one (INV-5/INV-6 "radius covering the retained points"). Storage gain is small (−1.3 % of a
caso-1 file on RJ; float32 and int32 are both 4 bytes, only compression improves); the point is
coherence with the 6 m GPS floor and an integer type for `{geocodebr}`. Do not re-propose decimals.

[LEARN:pipeline] Full `tar_make()` on `main` after PR #29 (2026-12-05, e941cc9): 1 h 8 min 40 s with `padronizacao` current (56 completed / 30 skipped / 0 errors); `uniao_agregados` 12 min (item 7). Read-back of caso 1 AC OK (int32, min 6, 6 dp, INV-7). vs v0.5.0: rows unchanged from the 12-04 comparison, but INV-6 lifts caso-1 mean desvio 8.1 → 16.1 m, share > 6 m 5.9 % → 19.1 %, 1.9 % of rows rise > 50 m. `compare_versions/compare_v050_v060.R` writes only the CSVs — `resultado.txt` is a stdout redirect, re-capture it on every re-run (`Rscript ... > resultado.txt`).
