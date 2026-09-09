---
paths:
  - "R/**/*.R"
  - "_targets.R"
---

# Confidential and Restricted Data

**The input to this pipeline is address-level microdata.** CNEFE 2022 records identify individual
buildings by street, number, CEP and coordinates. Treat the inputs as restricted and the outputs
as aggregated-but-still-sensitive.

---

## What is restricted

| Artifact | Status | Where |
|---|---|---|
| CNEFE microdata read via `{ipeadatalake}` | **Restricted** — IPEA network only | not in this repo |
| `data/cnefe_padrao_geocodebr/` (standardised microdata) | **Restricted** — address-level | gitignored |
| `data/relacao_endereco_setor/` (address → tract) | **Restricted** — address-level | gitignored |
| `data/cnefe_agregados_particionados/`, `cnefe_final_agregado_geocodebr/` | Aggregated; published as `{geocodebr}` reference tables | gitignored, released via `piggyback` |
| `data_raw/tracts_info.rds` | Public (IBGE tract areas) | committed |

`.gitignore` excludes `/data/`. **Do not remove that line, and do not `git add -f` anything under
`data/`.** The published aggregates reach users through a GitHub release
(`R/upload.R`), not through the repository.

## Rules

1. **Never paste microdata rows into a conversation, a commit message, an issue, a plan, or a
   session log.** When an example is needed for debugging, describe the row's structure or use a
   fabricated address — never a real one from the extract.
2. **Never send data to an external service.** No uploading a parquet to get it inspected, no
   web-fetching a sample, no third-party geocoder. Diagnosis happens locally with R.
3. **Aggregates are not automatically safe.** A `caso 1` group with `n_casos = 1` is a single
   real household, published at 6-decimal precision. If a disclosure question arises about
   small-`n` groups, raise it with the user — do not decide it silently, and do not add a
   suppression rule without approval.
4. **`{ipeadatalake}` paths are IPEA-internal.** Do not hardcode network paths into `R/`; do not
   document them in files that leave the network.
5. **Reproducibility claims must carry the caveat.** The README already states that the pipeline
   is not fully reproducible outside IPEA. Any environment snapshot, replication package or
   documentation this workflow produces must repeat it rather than imply an outsider can re-run
   `tar_make()`.

## When in doubt

Ask. The cost of asking is one message; the cost of publishing address-level data is not
recoverable.

## Cross-references

- [`content-invariants.md`](content-invariants.md) — the output contract these aggregates must meet.
- [`../skills/capture-environment/SKILL.md`](../skills/capture-environment/SKILL.md) — the environment ships even when the data cannot.
- [`../skills/replication-package/SKILL.md`](../skills/replication-package/SKILL.md) — restricted-data deposit language.
