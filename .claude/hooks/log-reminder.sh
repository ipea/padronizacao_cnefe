#!/usr/bin/env bash
# Stop hook — session-log reminder.
#
# Fires when the assistant finishes a turn. If quality_reports/session_logs/
# has no entry for today, emits a reminder using the modern hook protocol
# (exit 0 + JSON on stdout). Advisory: it asks, it does not block work.
#
# Suppress with CLAUDE_SKIP_LOG_REMINDER=1.
# bash, not python — Python is not installed on this machine (see MEMORY.md).

set -uo pipefail

[ "${CLAUDE_SKIP_LOG_REMINDER:-0}" = "1" ] && exit 0

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"
LOG_DIR="$PROJECT_DIR/quality_reports/session_logs"
TODAY="$(date +%Y-%m-%d)"

# Nothing to remind about if the directory was never created.
[ -d "$LOG_DIR" ] || exit 0

# A log for today already exists — stay quiet.
ls "$LOG_DIR"/"$TODAY"* >/dev/null 2>&1 && exit 0

# Only nag when the working tree actually changed this session.
if git -C "$PROJECT_DIR" diff --quiet HEAD 2>/dev/null; then
  if [ -z "$(git -C "$PROJECT_DIR" ls-files --others --exclude-standard 2>/dev/null)" ]; then
    exit 0
  fi
fi

printf '%s\n' "{\"systemMessage\": \"No session log for $TODAY in quality_reports/session_logs/, and the working tree has changes. Write one (templates/session-log.md) before wrapping up.\"}"

exit 0
