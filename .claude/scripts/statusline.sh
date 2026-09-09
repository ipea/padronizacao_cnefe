#!/usr/bin/env bash
# Claude Code status line: permission mode, model, git branch, plan status.
#
# Claude Code pipes a JSON session snapshot to stdin. Relevant keys:
#   .model.display_name      e.g. "Opus 5"
#   .permission_mode         e.g. "bypassPermissions" | "plan" | "acceptEdits" | "default"
#   .workspace.current_dir   absolute path of the cwd
#
# Parsed with sed, not python — Python is not installed on this machine
# (see MEMORY.md [LEARN:env]). The extraction is deliberately shallow: it takes
# the first match for each key, which is correct for this flat snapshot.
#
# Design goal: always show permission mode so prompt-fatigue is diagnosable at a glance.

set -euo pipefail

INPUT="$(cat)"

json_str() {
    # $1 = key name. Prints the first "key": "value" match, or nothing.
    printf '%s' "$INPUT" \
        | sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
        | head -1
}

mode="$(json_str permission_mode)"
model="$(json_str display_name)"
cwd="$(json_str current_dir)"

[ -n "$mode" ]  || mode="?"
[ -n "$model" ] || model="?"
[ -n "$cwd" ] && [ -d "$cwd" ] || cwd="$(pwd)"

case "$mode" in
    bypassPermissions) mode_badge="[BYPASS]" ;;
    acceptEdits)       mode_badge="[AUTO-EDIT]" ;;
    plan)              mode_badge="[PLAN]" ;;
    default)           mode_badge="[PROMPT]" ;;
    *)                 mode_badge="[$mode]" ;;
esac

# Optional enrichment (branch, dirty count, plan status, outdated targets).
# Wrapped in `set +e` so a probe failure can never blank the status line.
set +e
branch=""
dirty=""
if git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
    branch="$(git -C "$cwd" branch --show-current 2>/dev/null)"
    n="$(git -C "$cwd" status --porcelain 2>/dev/null | grep -c '.')"
    [ "${n:-0}" -gt 0 ] 2>/dev/null && dirty="±${n}"
fi

# Most-recent plan's status (DRAFT / APPROVED / COMPLETED).
plan_badge=""
latest_plan="$(ls -t "$cwd"/quality_reports/plans/*.md 2>/dev/null | head -1)"
if [ -n "$latest_plan" ]; then
    status_line="$(grep -im1 '^\*\*Status:\*\*' "$latest_plan" 2>/dev/null)"
    case "$status_line" in
        *COMPLETED*) plan_badge="plan:done" ;;
        *APPROVED*)  plan_badge="plan:approved" ;;
        *DRAFT*)     plan_badge="plan:DRAFT" ;;
    esac
fi
set -e

line="$mode_badge  $model"
[ -n "$branch" ] && line="$line  @ $branch"
[ -n "$dirty" ] && line="$line $dirty"
[ -n "$plan_badge" ] && line="$line  $plan_badge"

printf '%s' "$line"
