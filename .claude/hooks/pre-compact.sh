#!/usr/bin/env bash
# PreCompact hook — context-survival checklist.
#
# Fires before the conversation is compacted. Prints the checklist from
# .claude/rules/plan-first-workflow.md so anything that must survive compression
# is on disk first. Advisory only: never blocks.
#
# bash, not python — Python is not installed on this machine (see MEMORY.md).

set -uo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"
LOG_DIR="$PROJECT_DIR/quality_reports/session_logs"
PLAN_DIR="$PROJECT_DIR/quality_reports/plans"
TODAY="$(date +%Y-%m-%d)"

today_log="none for $TODAY"
if [ -d "$LOG_DIR" ] && ls "$LOG_DIR"/"$TODAY"* >/dev/null 2>&1; then
  today_log="present"
fi

latest_plan="none"
if [ -d "$PLAN_DIR" ]; then
  found="$(ls -t "$PLAN_DIR"/*.md 2>/dev/null | head -1 || true)"
  [ -n "$found" ] && latest_plan="$(basename "$found")"
fi

draft_warning=""
if [ "$latest_plan" != "none" ] && grep -qi '^\*\*Status:\*\* *DRAFT' "$PLAN_DIR/$latest_plan" 2>/dev/null; then
  draft_warning="  !! Latest plan is still marked DRAFT — approve or update it before losing context."
fi

cat <<EOF
Context is about to be compacted. Before it is, confirm:

  [ ] MEMORY.md has this session's [LEARN] entries
  [ ] Session log is current (last ~10 min)     -> $today_log
  [ ] Active plan is saved to disk              -> $latest_plan
  [ ] Open questions are written down
$draft_warning
Anything not on disk does not survive this boundary.
EOF

exit 0
