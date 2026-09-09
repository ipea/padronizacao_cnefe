# Agent Fleet Manifest

The four specialist subagents defined in this repo, what each is for, the model tier it runs at
([`model-routing.md`](../rules/model-routing.md)), and which skill dispatches it. Reviewers are
**read-only** — they report `FINDING`s per [`orchestration-schemas.md`](orchestration-schemas.md);
none of them edit files.

> **Keep this in sync** with `.claude/agents/*.md` frontmatter (`model:` / `effort:`). Nothing
> checks it automatically — update it by hand when you add or retier an agent.

## High-judgment tier — Opus, effort: high

A wrong "looks fine" from one of these is expensive: a silently wrong reference table published to
`{geocodebr}` users. Never demote to save cost ([`model-routing.md`](../rules/model-routing.md)).

| Agent | Role | Read/Write | Dispatched by |
|---|---|---|---|
| `verifier` | End-to-end pipeline verification gate (`tar_validate`, output read-back, invariants) | read-only | `/commit` |

## Review / critique tier — Sonnet, effort: high

| Agent | Role | Read/Write | Dispatched by |
|---|---|---|---|
| `r-reviewer` | R pipeline review — `targets` contract, `data.table`/`arrow` idioms, numerical discipline, INV-1 … INV-9 | read-only | `/review-r` |
| `humanize-auditor` | AI-voice tell detection in prose (10 categories) | read-only | `/humanize` |

## Mechanical / voting tier — Haiku

| Agent | Role | Read/Write | Dispatched by |
|---|---|---|---|
| `promote-memory-council` | Five-critic vote on `[LEARN]` promotion (generality / staleness / redundancy / evidence / format) | read-only | `/promote-memory` |

## Agents that are NOT in this repo

The upstream template shipped a lecture/manuscript fleet — `editor`, `domain-referee`,
`methods-referee`, `claim-verifier`, `domain-reviewer`, `quarto-critic`, `quarto-fixer`,
`beamer-translator`, `tikz-reviewer`, `slide-auditor`, `proofreader`, `pedagogy-reviewer`,
`sim-reviewer`, `r-package-reviewer`. Those were removed on 2026-09-09 as inapplicable to a data
pipeline. Some remain available from the host-global `~/.claude/agents/` install; nothing in this
repo dispatches them.
