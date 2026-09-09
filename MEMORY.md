# Project Memory — padronizacao_cnefe

Corrections and learned facts that persist across sessions.
When a mistake is corrected, append a `[LEARN:category]` entry below.

Keep this file **under ~200 lines** — it loads into context every session. Entries that stop being
true get deleted, not annotated.

---

## Environment

[LEARN:env] **No Python on this machine.** `python`, `python3` and `py` are all absent from PATH
(Windows Server 2022). Anything that must run as a hook, gate or script has to be bash (Git Bash
is present) or `Rscript` (R 4.6.0). The upstream workflow template assumed `python3` for all six
of its hooks and its quality scorer; none of that could ever have run here.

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

[LEARN:pipeline] `codigo_uf` is currently subset to `[1:10]` in `_targets.R` — a development
subset, not the full 27 UFs. Do not "fix" it without asking; do not report results as national.

[LEARN:pipeline] The 12 aggregation cases, their output folder names, and `schema_cnefe` are three
views of one fact. The folder name is derived (`colunas_agregacao` minus `estado` and `code_muni`),
so adding or reordering a grouping column silently renames a directory. Cited as INV-1 in
`.claude/rules/content-invariants.md`.

[LEARN:pipeline] `data.table::setDTthreads(1)` inside target functions is deliberate — `crew`
already parallelises across branches, so letting data.table thread too oversubscribes the box.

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
