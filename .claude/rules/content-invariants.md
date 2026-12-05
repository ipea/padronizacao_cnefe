---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Pipeline Invariants (INV-1 … INV-9)

Numbered non-negotiable properties of this pipeline. Reviewers and audit agents cite them by
number ("violates INV-4") when flagging issues. Breaking one is not a style problem — it produces
silently wrong reference tables that `{geocodebr}` will ship to users.

---

**INV-1 — Cases, folders and schema stay in sync.**
`selecionar_colunas()` defines 12 cases. The output folder name is derived as
`setdiff(colunas_agregacao, c("estado", "code_muni"))` joined by `_`. Adding, removing or
reordering a grouping column therefore renames a directory *and* changes the written schema.
All three views — the function, the folder tree under
`data/cnefe_agregados_particionados/2022/<versao_dados>/`, and the table in `CLAUDE.md` — must be
updated together.

**INV-2 — Every `format = "file"` target returns the paths it wrote.**
`targets` invalidates on the returned path's hash. A target function that returns data, `NULL`,
or a path it did not actually write breaks invalidation without erroring.

**INV-3 — Paths are relative to the repo root.**
`./data/...`, `./data_raw/...`. No absolute path, no drive letter, no `~`. The pipeline runs on
`crew` workers whose working directory is the project root.

**INV-4 — Coordinates are rounded to 6 decimal places before write, and only then.**
Rounding earlier changes the trimming and dispersion computations; not rounding at all inflates
parquet size for ~0.1 m of false precision.

**INV-5 — `desvio_metros` always carries the +6 m GPS floor and is an integer number of metres.**
The CNEFE field GPS has a minimum error of ~5.8 m. A dispersion reported without it understates
uncertainty for single-point and tightly-clustered groups. Since 2026-12-05 (issue #26) the column
is `int32`: `ceiling()` of the maximum distance to the trimmed centroid, so the declared radius
never falls below the real one, plus 6. Do not round half-to-even and do not store decimals.

**INV-6 — The trimming percentile is 0.95, applied in two stages, and only to groups with more
than 20 points.**
`resumo_espacial_vetorizado()` averages the points within the 95th distance percentile of the raw
centroid, then re-centroids on that trimmed set before measuring the radius. Groups with
`n <= n_minimo_aparo` (20) are not trimmed: the type-7 quantile sits below the maximum for every
n except 21, 41, …, so trimming small groups always discarded the farthest point and collapsed
2-point groups onto one address (decision 2026-12-05). Collapsing the two stages into one, or
changing the threshold, changes published coordinates and `desvio_metros`.

**INV-7 — `cod_setor` is `NA` when a group spans more than one census tract.**
`agregar_setor()` returns `NA_real_` on ties by design — an aggregated address that straddles
tracts has no single tract. Do not substitute a mode, a first value, or the largest tract.

**INV-8 — CRS is EPSG:4674 (SIRGAS 2000) throughout.**
Any `sf`/`terra`/`duckspatial` step that reprojects must reproject back before coordinates are
written. Distances are computed on lon/lat, never on projected metres: `distancia_haversine()`
(sphere, R = 6 378 137 m) in the aggregation since 2026-12-04 — it over-estimates the WGS84
geodesic by ~0.3 % (≤ 3.3 m on AC/RJ pairs), far below the 6 m GPS floor, and is 4× faster than
`terra::distance()` at RJ scale. Replacing it by a geodesic (terra, `geosphere::distGeo`) or
changing the radius changes every multi-point `desvio_metros` and some `lon`/`lat`.

**INV-9 — The coordinate-quality filter is applied before aggregation.**
Keep `nv_geo_coord <= 4`, plus levels 5–6 only where the tract area is ≤ 0.1 km². Applying it
after aggregation would let imprecise points pull the group mean.

---

## Cross-references

- [`CLAUDE.md`](../../CLAUDE.md) — the 12-case table, the output schema, and the domain constants.
- [`verification-protocol.md`](verification-protocol.md) — how to check these after a change.
- [`r-code-conventions.md`](r-code-conventions.md) — the coding standards these sit on top of.
