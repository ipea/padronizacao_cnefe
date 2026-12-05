# CLAUDE.md — padronizacao_cnefe

**Project:** Standardisation and re-aggregation of the Brazilian address cadaster (CNEFE 2022)
**Institution:** IPEA — `ipeaGIT/padronizacao_cnefe`
**Purpose:** produce the parquet reference tables that [`{geocodebr}`](https://github.com/ipeaGIT/geocodebr) uses to geocode Brazilian addresses.
**Branch:** main

---

## Core Principles

- **Plan first** — enter plan mode before non-trivial tasks; save plans to `quality_reports/plans/`
- **Verify after** — every task ends with `tar_validate()` and, when outputs changed, a read-back of one written parquet
- **Minimum intervention** — change only what the request requires; no opportunistic refactors
- **`_targets.R` is the pipeline's source of truth** — the DAG defines what runs and in what order
- **Never run a full `tar_make()` unprompted** — it reads internal IPEA data and rewrites `data/`
- **[LEARN] tags** — when corrected, append `[LEARN:category] wrong → right` to [MEMORY.md](MEMORY.md)

Cross-session context lives in [MEMORY.md](MEMORY.md); plans, specs and session logs in [quality_reports/](quality_reports/).

---

## Folder Structure

```
padronizacao_cnefe/
├── CLAUDE.md              # This file
├── MEMORY.md              # Cross-session [LEARN] entries
├── .claude/               # Rules, skills, agents, hooks, settings
├── _targets.R             # Pipeline definition (the DAG)
├── _targets/              # targets metadata + object store
├── R/                     # All pipeline code (sourced by tar_source("./R"))
├── data_raw/              # Small committed inputs (tracts_info.rds, crosswalk_setores_2010_2022.parquet); the IBGE xlsx is gitignored
├── data/                  # Pipeline outputs — gitignored
├── figures/               # DAG screenshots for the README
├── renv/ + renv.lock      # Dependency management
├── quality_reports/       # Plans, specs, session logs, merge reports
└── templates/             # Session log, quality report, spec templates
```

`data/` holds four output trees: `cnefe_padrao_geocodebr/` (standardised microdata),
`relacao_endereco_setor/` (address → census tract), `cnefe_agregados_particionados/` (per-UF
aggregates), `cnefe_final_agregado_geocodebr/` (national tables). All partitioned by
`2022/<versao_dados>/`.

---

## The Pipeline

Defined in `_targets.R`, code in `R/`. Every target uses `format = "file"` and its function
**returns the path(s) it wrote**.

| Target | Function (file) | Branching | Writes |
|---|---|---|---|
| `versao_dados` | literal (`"v0.6.0"`) | — | — |
| `codigo_uf` | literal: the 27 UF codes in size-descending order (SP first) — see the comment in `_targets.R` | — | — |
| `census_tracts_2022` | `download_census_tracts()` (`R/download_census_tracts.R`) | — | `data/census_tracts_2022.parquet` |
| `historico_setores` | `download_historico_setores()` (`R/download_historico_setores.R`) | — | `data_raw/Historico_formacao_Setores_Censitarios_2010_2022.xlsx` (gitignored) + `data_raw/crosswalk_setores_2010_2022.parquet` (committed) |
| `identificacao_setor` | `identificar_setores()` (`R/identificacao_setor.R`) — 4 passos: código publicado → preliminar 2022 com contenção → `within` na UF → mais próximo no município | `map(codigo_uf)` | `data/relacao_endereco_setor/` |
| `padronizacao` | `padronizar_cnefe()` (`R/padronizacao.R`) | `map(codigo_uf)` | `data/cnefe_padrao_geocodebr/` |
| `agregacao` | `agregar_cnefe()` (`R/agregacao.R`) | `map(padronizacao, identificacao_setor)` | `data/cnefe_agregados_particionados/` |
| `uniao_agregados` | `unir_cnefe_agregado()` (`R/uniao_agregados.R`) | — | `data/cnefe_final_agregado_geocodebr/` |
| `upload` | `upload_arquivos()` (`R/upload.R`) | — | GitHub release — **currently commented out** |

**Current state:** all 27 UFs run (`codigo_uf` is a literal vector, largest UFs first so SP does not end the run alone);
`ncores <- floor(.40 * parallelly::freeCores()[1])` (`_targets.R:9`). `upload` is commented out.
The pipeline must be launched with R 4.6.1 from the repo root — see MEMORY.md.

**Reproducibility caveat:** `padronizar_cnefe()` reads CNEFE through `{ipeadatalake}`, available
only inside the IPEA network. The pipeline is not runnable end-to-end outside IPEA.

---

## Commands

```r
# Validate the DAG without running anything (the default verification step)
Rscript -e "targets::tar_validate()"

# What would a re-run invalidate?
Rscript -e "targets::tar_outdated()"

# Inspect errors from the last run
Rscript -e "targets::tar_meta(fields = error, complete_only = TRUE)"

# Visualise the DAG
Rscript -e "source('_targets.R'); targets::tar_visnetwork(targets_only = TRUE)"

# Read one branch's output for inspection
Rscript -e "targets::tar_read(agregacao, branches = 1)"

# Dependencies
Rscript -e "renv::restore()"    # install
Rscript -e "renv::snapshot()"   # record
```

**Running the pipeline** (`targets::tar_make()`, optionally `tar_make(names = ...)`) requires
explicit approval each time — it is long-running, IPEA-network-bound, and overwrites `data/`.

---

## The 12 Aggregation Cases

`selecionar_colunas()` (`R/agregacao.R:233`) defines 12 grouping combinations. The output folder
name is the grouping columns minus `estado` and `code_muni`, joined by `_` — so the table below,
the function, and the directories under `data/cnefe_agregados_particionados/2022/<versao>/` must
always agree (INV-1 in [`.claude/rules/content-invariants.md`](.claude/rules/content-invariants.md)).

All 12 cases include `estado`, `municipio`, `code_muni`. The extra columns:

| Caso | + logradouro | + numero | + cep | + localidade | Output folder |
|---|---|---|---|---|---|
| 1 | ✓ | ✓ | ✓ | ✓ | `municipio_logradouro_numero_cep_localidade` |
| 2 | ✓ | ✓ | ✓ | | `municipio_logradouro_numero_cep` |
| 3 | ✓ | ✓ | | ✓ | `municipio_logradouro_numero_localidade` |
| 4 | ✓ | ✓ | | | `municipio_logradouro_numero` |
| 5 | ✓ | | ✓ | ✓ | `municipio_logradouro_cep_localidade` |
| 6 | ✓ | | ✓ | | `municipio_logradouro_cep` |
| 7 | ✓ | | | ✓ | `municipio_logradouro_localidade` |
| 8 | ✓ | | | | `municipio_logradouro` |
| 9 | | | ✓ | ✓ | `municipio_cep_localidade` |
| 10 | | | ✓ | | `municipio_cep` |
| 11 | | | | ✓ | `municipio_localidade` |
| 12 | | | | | `municipio` |

**Case-dependent filtering** (`R/agregacao.R:89–109`):

- **Casos 1–4** (`numero` is identifying): drop rows where `is.na(numero)` — two unnumbered
  addresses on the same street are not necessarily the same address.
- **Casos 1–8** (`logradouro` is identifying): drop `SEM DENOMINACAO`, `PROJETADA`/`PROJETADO`
  and `PARTICULAR` street names — these are not unique within a município/bairro.

---

## Output Parquet Schema

`schema_cnefe` (`R/agregacao.R:158`). Each case writes the subset of these columns matching its
grouping, ordered `colunas_agregacao, endereco_completo, n_casos, lon, lat, desvio_metros,
cod_setor, n_setor`.

| Column | Arrow type | Notes |
|---|---|---|
| `estado` | `string` | UF abbreviation; also the partition key (`estado=RJ`) |
| `municipio` | `string` | |
| `code_muni` | `int32` | IBGE code; excluded from the folder name |
| `localidade` | `string` | ≈ neighbourhood |
| `cep` | `string` | keep as string — leading zeros |
| `numero` | `int32` | |
| `logradouro` | `large_utf8` | per-UF only — see the note on string types below |
| `endereco_completo` | `large_utf8` | built by `adicionar_coluna_de_endereco()`; per-UF only |
| `n_casos` | `int32` | `.N` — points aggregated |
| `lon`, `lat` | `float` | rounded to **6 decimal places** before write |
| `desvio_metros` | `int32` | spatial dispersion in whole metres, `ceiling()` of the max distance, **+ 6 m** (issue #26, 2026-12-05) |
| `cod_setor` | `int64` | `NA` when the group spans more than one tract (`agregar_setor()`) |
| `n_setor` | `int32` | distinct tracts in the group |

Written with `compression = "zstd"`, `compression_level = 22`.

**The arrow string types apply to the per-UF aggregates only.** `schema_cnefe` is passed to `arrow`
by `agregar_cnefe()` when writing `data/cnefe_agregados_particionados/`. The national tables in
`data/cnefe_final_agregado_geocodebr/` are written by `unir_cnefe_agregado()` with duckdb
`COPY ... TO ... (FORMAT parquet, COMPRESSION zstd, COMPRESSION_LEVEL 20)`, which does not emit the
`ARROW:schema` metadata key — so there `logradouro` and `endereco_completo` read back as `string`,
not `large_utf8`. This is expected, not drift: parquet has a single physical type for both
(`BYTE_ARRAY`), the file bytes are identical, duckdb types both as `VARCHAR`, and duckdb's `VARCHAR`
has no int32-offset ceiling. Do not "fix" it by changing `schema_cnefe` — that buys nothing and
invalidates `agregacao`.

---

## Domain Constants (do not change silently)

| Constant | Value | Where | Rationale |
|---|---|---|---|
| Coordinate-quality filter | keep `nv_geo_coord <= 4`, or levels 5–6 when `area_km2 <= 0.1` | `agregacao.R:67` | levels 5 (locality) and 6 (tract) are only precise enough in tracts ≤ 0.1 km² (≈ one h3 res-9 cell) |
| Trimming percentile | `0.95` | `resumo_espacial_vetorizado()` (`agregacao.R`) | discard the 5 % of points farthest from the centroid — only in groups with more than `n_minimo_aparo` points |
| Minimum group size for trimming | `n_minimo_aparo = 20` | `resumo_espacial_vetorizado()` (`agregacao.R`) | type-7 quantile at 0.95 is below the maximum for every n ≠ 21, 41, …, so small groups always lost their farthest point; n = 2 collapsed onto one address (99.5 % of RJ pairs had desvio 6 m). One point is 5 % of 20. Adopted 2026-12-05 |
| GPS floor | `+6L` m | `agregacao.R` (`agregar_cnefe()`) | minimum CNEFE field-GPS error ([IBGE](https://biblioteca.ibge.gov.br/visualizacao/livros/liv102063.pdf)) |
| Coordinate precision | 6 dp | `agregacao.R:144–145` | ≈ 0.1 m |
| CRS | EPSG:4674 (SIRGAS 2000) | throughout | |
| Distance formula | haversine, R = 6 378 137 m | `distancia_haversine()` (`agregacao.R`) | spherical, +0.3 % vs WGS84 geodesic (≤ 3.3 m); adopted 2026-12-04 for speed (−23 % on RJ) — see `quality_reports/issues/2026-12-04_optimisation-tier1/` |
| Tract on ties | `NA_real_` | `agregar_setor()` | a group spanning several tracts has no single tract |

**Two-stage coordinate logic.** `resumo_espacial_vetorizado()` (called by `agregar_grupos()`)
returns, per group, the mean of the coordinates within the 95th distance percentile of the raw
centroid, re-centroids on that trimmed set and returns the maximum distance to it — the radius
covering the retained points. Groups with `n <= n_minimo_aparo` (20) skip the trim. The legacy
per-group `coord_media_duas_etapas()` / `desvio_duas_etapas()` are kept as documentation of the
same rule (without the minimum-n guard). `R/agregacao.R` also carries unused variants (`mean_coord_2step_numero()`,
`distance_percentile_2step_numero()`, `get_aprox_coord()`) that interpolate linearly on `numero`;
they are not wired into `agregar_cnefe()`.

---

## Stack & Environment

`targets` + `crew`/`mirai` orchestration; `data.table` for in-memory aggregation; `arrow` for
parquet I/O; `duckdb`/`duckplyr`/`duckspatial` for out-of-core queries; `sf`/`terra`/`sfheaders`/
`lwgeom` for geometry; `geobr` for census tracts; `enderecobr` for the address standard;
`ipeadatalake` for CNEFE input (IPEA-internal); `piggyback` for releases.

**This machine:** Windows Server 2022, R 4.5.1 (`Rscript` on PATH), Git Bash. **`quarto` is not on PATH** — see MEMORY.md for the usable binary.
**No Python of any kind is installed** — no hook, script or skill may depend on it.

---

## Conventions

Full rules in [`.claude/rules/`](.claude/rules/). The ones that bite most often:

- Paths are **always relative** to the repo root (`./data/...`) — never absolute, never `L:/...`
- `data.table::setDTthreads(1)` inside target functions — `crew` already parallelises across branches
- Target functions **return the file paths they wrote** (required by `format = "file"`)
- `TRUE`/`FALSE`, never `T`/`F`; explicit `na.rm=` on `mean`/`sum`/`quantile`
- Never `==` on doubles
- Progress via `cli::cli_progress_step()`, not `print()`/`cat()`
- Portuguese domain names (`padronizacao`, `agregacao`, `desvio_metros`) stay verbatim — do not anglicise
