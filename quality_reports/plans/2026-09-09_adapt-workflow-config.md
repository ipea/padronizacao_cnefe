# Plan — Adapt the Claude Code academic workflow to `padronizacao_cnefe`

**Status:** COMPLETED
**Date:** 2026-09-09
**Scope:** configuration only — no changes to `R/*.R`, `_targets.R`, or any pipeline output.

---

## Context

The repo carries a fork of `pedrohcgs/claude-code-my-workflow`, dropped in unmodified. That
template was built for a **Beamer/Quarto econometrics lecture repo**; this repo is an
**R + `targets` data pipeline** that standardises CNEFE 2022 addresses and aggregates them into
12 parquet reference tables for `{geocodebr}`. The mismatch is not cosmetic — most of the
configuration is currently inert, and some of it is actively wrong:

| Problem | Evidence |
|---|---|
| **All 6 hooks are dead** | `.claude/settings.json` wires `.claude/hooks/*.py` + `notify.sh`; `.claude/hooks/` **does not exist**. Every hook also calls `python3` — no Python of any kind is on this machine (`python`, `python3`, `py` all NOT FOUND; only Rscript / quarto / git). |
| **No path-scoped rule ever fires** | Rules are scoped to `Slides/**`, `Quarto/**`, `scripts/**/*.R`, `Figures/**`. This repo's code lives in `R/`. None of those directories exist. |
| **One rule fires and is wrong** | `r-package-conventions.md` is scoped to `R/**/*.R` and imposes CRAN rules (no `library()`, roxygen `NAMESPACE`, `man/`) on a non-package pipeline. |
| **`CLAUDE.md` is the unfilled template** | `[YOUR PROJECT NAME]`, Beamer environments, Quarto CSS classes, a `HelloWorld.tex` lecture table, and `scripts/*.sh` commands that don't exist. |
| **`MEMORY.md` is the wrong repo's memory** | 171 lines of `[LEARN]` entries about the *template's own* v1.5–v1.9 releases and PRs #70–#93. Zero CNEFE content. It loads into context every session. |
| **`meta-governance.md` likewise** | ~200 lines of "this repo is also a public template" governance, loaded every session. This repo is not a template. |
| **Dangling references** | `.claude/rules/exploration-fast-track.md` is cited by 5 files and does not exist. `quality_score.py`, `check-surface-sync.sh`, `check-palette-sync.sh`, `install-hooks.sh`, `sync_to_docs.sh` are cited across rules/skills/CLAUDE.md — `scripts/` does not exist. |

**Outcome:** a small, honest configuration where every rule fires on real paths, every referenced
script exists, `CLAUDE.md` describes this pipeline, and `MEMORY.md` starts clean.

### Decisions taken (2026-09-09)

1. **Git scope** — commit everything: `.claude/`, `CLAUDE.md`, `MEMORY.md`, `templates/`, `quality_reports/`.
2. **Language** — English prose; Portuguese domain terms (`padronizacao`, `caso 1–12`, `nv_geo_coord`, `coord_media_duas_etapas`, `desvio_metros`) kept verbatim, never translated.
3. **Prune** — moderate: delete clearly dead slide/LaTeX/package surfaces; keep borderline ones (`proofread`, `humanize`, `verify-claims`, `replication-package`, `audit-reproducibility`).
4. **Enforcement** — two bash hooks via Git Bash; no numeric score, an explicit R-pipeline checklist gate instead.

---

## Pass 1 — Delete dead surfaces

Files are currently **untracked**, so deletion is a plain `rm` (nothing to recover from git;
this is the last moment to change your mind cheaply).

**Skills (5 of 24 removed → 19):**
`deploy` (Quarto→Pages), `pedagogy-review`, `devils-advocate`, `scaffold-exercises` (all lecture
teaching), `r-package-check` (this is not a package — no `DESCRIPTION`/`NAMESPACE`).
Also `deep-audit` — it audits the template's own surface-sync counts via `scripts/check-*.py`,
which don't exist. **Total: 6 removed → 18 skills.**

**Rules (6 of 19 removed → 13):**
`single-source-of-truth.md` (Beamer is authoritative — no Beamer here), `cross-artifact-review.md`
(paper↔code — no manuscripts), `stata-code-conventions.md` (no Stata),
`simulation-conventions.md` (no Monte Carlo), `r-package-conventions.md` (misfires on `R/`),
`meta-governance.md` (template governance; loads every session).

**Agents (1 of 5 removed → 4):** `r-package-reviewer.md`.

Then sweep every remaining file for references to the deleted surfaces and to
`exploration-fast-track.md` / `scripts/*.{py,sh}`, and remove those lines rather than leaving
dangling links. Files known to carry them: `orchestrator-protocol.md`, `orchestrator-research.md`,
`r-code-conventions.md`, `post-flight-verification.md`, `.claude/WORKFLOW_QUICK_REF.md`,
`.claude/agents/verifier.md`, `.claude/skills/commit/SKILL.md`, `.claude/references/*`.

## Pass 2 — Rewrite the two project-facing documents

**`CLAUDE.md`** — full rewrite against the real pipeline:
- Project/institution: CNEFE 2022 address standardisation for `{geocodebr}`, IPEA (`ipeaGIT/padronizacao_cnefe`).
- Folder structure as it actually is: `R/`, `_targets/`, `data/`, `data_raw/`, `figures/`, `renv/`, plus the new `quality_reports/`.
- Pipeline map from `_targets.R`: `versao_dados` → `codigo_uf` → `census_tracts_2022` → `identificacao_setor` → `padronizacao` → `agregacao` → `uniao_agregados` (→ `upload`, currently commented out). Note the branching (`pattern = map(codigo_uf)`) and that `codigo_uf` is presently subset to `[1:10]` — a dev subset, not the full 27 UFs.
- Commands: `targets::tar_make()`, `tar_validate()`, `tar_outdated()`, `tar_visnetwork()`, `tar_meta(fields = error, complete_only = TRUE)`, `renv::restore()`, `renv::snapshot()`.
- Replace the "Beamer Environments" / "Quarto CSS" tables with the two tables that matter here:
  **the 12 aggregation cases** (`selecionar_colunas()` → grouping columns → output folder name) and
  **the output parquet schema** (`schema_cnefe` in `R/agregacao.R:158`).
- Key domain constants, each with its source line: the `nv_geo_coord <= 4 | (5:6 & area_km2 <= 0.1)` filter (`agregacao.R:67`), the 0.95 trimming percentile, the +6 m GPS floor on `desvio_metros` (`agregacao.R:130`, IBGE source), coordinates rounded to 6 dp, `agregar_setor()` returning `NA` on ties.
- Environment note: **no Python on this machine**; Rscript 4.6.0 + Git Bash + quarto only.

**`MEMORY.md`** — replace wholesale. Keep only the ~4 genuinely transferable workflow `[LEARN]`
entries (spec-then-plan, context survival, plans-on-disk, summary-parity/two-strikes); drop all
171 lines of template-release history. Seed with CNEFE-specific entries capturing what this
session established (no Python; `R/` not `scripts/`; pipeline is `targets`-orchestrated).

**`.claude/WORKFLOW_QUICK_REF.md`** — fill the `[YOUR ...]` placeholders with this project's
non-negotiables: relative `./data/...` paths only, `data.table::setDTthreads(1)` inside targets
workers, parquet written with `zstd` level 22, coordinates at 6 dp, no `T`/`F`.

## Pass 3 — Rescope and rewrite the surviving rules

Mechanical rescope — in every remaining rule's `paths:` frontmatter, replace
`scripts/**/*.R` | `Figures/**/*.R` | `explorations/**` with `R/**/*.R` and `_targets.R`.
Affects `r-code-conventions.md`, `quality-gates.md`, `orchestrator-research.md`,
`replication-protocol.md`.

Three rules need more than a rescope:

- **`r-code-conventions.md`** — drop §4 Visual Identity (institutional palette, `theme_custom`,
  Beamer `ggsave` dimensions) and §5 RDS pattern; drop the `set.seed()` requirement (this pipeline
  is deterministic — no RNG anywhere in `R/`). Keep §7 line length and §8 numerical discipline
  (float equality and explicit `na.rm` are live concerns in `coord_media_duas_etapas()` /
  `desvio_duas_etapas()`). Add the idioms this repo actually uses: `data.table` by-reference
  updates and joins, `arrow` schema-first writes, `duckdb`/`duckplyr` lazy queries, functions
  returning **file paths** for `targets` `format = "file"`, and `cli::cli_progress_step()` messaging.

- **`content-invariants.md`** — rewrite the INV list from Beamer/palette invariants to **pipeline
  invariants**, so reviewers can cite them by number. Draft set: 12 cases ↔ 12 output folders ↔
  `schema_cnefe` must stay in sync; `nome_agregacao` is derived from `colunas_agregacao` minus
  `estado`/`code_muni` and must match the on-disk folder names; every target function returns the
  path(s) it wrote; coordinates always rounded to 6 dp before write; `desvio_metros` always
  carries the +6 m floor; CRS 4674 throughout; no absolute paths.

- **`verification-protocol.md`** — replace the Quarto/`sync_to_docs.sh` procedure with the
  targets one: after any change under `R/` or to `_targets.R`, run `targets::tar_validate()`,
  then `tar_outdated()` to show what a re-run would invalidate, and — for changes to
  `agregacao.R` — read back one written parquet and check schema + row count before declaring done.
  **Never run a full `tar_make()` without asking**: it reads internal IPEA data and rewrites `data/`.

- **`quality-gates.md`** — remove the 80/90/95 numeric scores and all `quality_score.py` /
  `install-hooks.sh` / `.githooks/pre-commit` claims (none exist, none can run). Replace with an
  explicit pre-commit **checklist**: `tar_validate()` clean · no absolute paths · no `T`/`F` ·
  explicit `na.rm` · output schema unchanged or change documented · session log current.
  `orchestrator-protocol.md` and `.claude/references/*` get the same claims stripped so the docs
  stop asserting enforcement that does not exist.

## Pass 4 — Make enforcement real (small, bash-only)

Rewrite `.claude/settings.json`'s `hooks` block to just two, both bash (Git Bash is present):

- `.claude/hooks/pre-compact.sh` (PreCompact) — prints the context-survival checklist from
  `plan-first-workflow.md`.
- `.claude/hooks/log-reminder.sh` (Stop) — reminds when `quality_reports/session_logs/` has no
  entry for today. Modern block protocol (exit 0 + JSON on stdout), advisory only.

Drop `git-guardrails`, `notify`, `context-monitor`, `claim-reconcile`, `post-compact-restore` —
none exist and none are load-bearing here. Keep the existing bash `statusline.sh`.

Create the directories the config already promises: `quality_reports/{plans,specs,session_logs,merges}`
with `.gitkeep`.

Also flag for your call, not changed by me: `permissions.defaultMode` is `bypassPermissions`
with `Bash(*)` allowed, on a repo whose pipeline writes to `./data/`. I'll leave it as-is unless
you say otherwise.

## Pass 5 — `.gitignore` and adapt `/commit`

`.gitignore` currently has `/data/` (correct — outputs stay out of git). Add `_targets/meta/*`
noise only if you want it; otherwise leave. Add nothing for `.claude/` since we're committing it.

Adapt `.claude/skills/commit/SKILL.md` to run the Pass-4 checklist instead of `quality_score.py`
and `check-surface-sync.sh`, and to keep the required attribution trailers.

---

## Proposed project-specific customisations (new, small)

1. **`R/**` reviewer prompt** — retune `.claude/agents/r-reviewer.md` from ggplot/analysis-script
   review to `data.table` / `arrow` / `duckdb` / `targets` review, with this pipeline's known
   traps as explicit checks: by-reference mutation leaking across branches, `uniqueN(cod_setor)`
   computed *after* `cod_setor` is overwritten in the same `.()` block (`agregacao.R:120–121` — worth
   a look), `quantile()` type on small groups, and single-point groups in
   `coord_media_duas_etapas()` / `desvio_duas_etapas()`.
2. **Deferred, not built now:** a `/check-parquet` skill that diffs output schema + row counts per
   UF across `versao_dados` releases. Genuinely useful, but it is new code and the ask was minimum
   intervention — propose it, build it when you want it.

---

## Files touched

**Deleted:** 6 skill dirs, 6 rules, 1 agent (listed in Pass 1).
**Rewritten:** `CLAUDE.md`, `MEMORY.md`, `.claude/WORKFLOW_QUICK_REF.md`, `.claude/settings.json`,
`.claude/rules/{r-code-conventions,content-invariants,verification-protocol,quality-gates}.md`,
`.claude/agents/{r-reviewer,verifier}.md`, `.claude/skills/commit/SKILL.md`.
**Edited (rescope / dangling-ref sweep):** remaining rules, `.claude/references/*`, surviving skills.
**Created:** `.claude/hooks/{pre-compact,log-reminder}.sh`, `quality_reports/*/.gitkeep`.
**Untouched:** everything under `R/`, `_targets.R`, `_targets/`, `data/`, `renv.lock`, `README.md`.

## Verification

1. `ls .claude/hooks` — both scripts exist and are executable; run each once by hand, confirm exit 0.
2. `grep -rn "scripts/quality_score\|check-surface-sync\|check-palette-sync\|install-hooks\|sync_to_docs\|exploration-fast-track\|python3" .claude CLAUDE.md MEMORY.md` — **must return nothing**.
3. `grep -rn "Slides/\|Quarto/\|Beamer\|explorations/" .claude/rules` — only in files where it is deliberate (none expected).
4. For each deleted skill/rule/agent, `grep -rn "<name>" .claude CLAUDE.md` returns nothing.
5. Every `paths:` glob in `.claude/rules/*.md` matches at least one real file — check each against `git ls-files` + the untracked tree.
6. `Rscript -e 'targets::tar_validate()'` still passes — proves the config work touched no pipeline code.
7. `git status` — only configuration paths changed; `R/`, `_targets.R`, `data/` untouched.
8. Report back: surface counts before/after, and the full list of deletions, for your sign-off before any commit.

**No commit** as part of this plan. Changes are left in the working tree for review; `/commit`
only on your explicit instruction.
