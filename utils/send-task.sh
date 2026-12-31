#!/usr/bin/env bash
# Dispatch a task to one of the active workers via a dispatch file + pointer.
# infra-engineer is dispatchable when enabled at bootstrap (persisted) or
# via TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1.
# Long task bodies never travel inline through tmux paste.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$ROOT/lib/common.sh"

WORKER="${1:-}"
TASK_TEXT="${2:-}"
if [[ -z "$WORKER" ]] || ! is_worker "$WORKER"; then
  echo "ERROR: worker must be one of: ${WORKERS[*]}" >&2
  exit 2
fi

PANE="$(pane_for_role "$WORKER")"
if [[ -z "$PANE" ]]; then
  echo "ERROR: worker '$WORKER' not found in tmux session '$SESSION_NAME'" >&2
  exit 1
fi

if [[ -n "$TASK_TEXT" ]]; then TEXT="$TASK_TEXT"; else TEXT="$(cat)"; fi
[[ -n "$TEXT" ]] || { echo "ERROR: no task text provided" >&2; exit 2; }

ensure_state_dirs
TS="$(date '+%Y%m%d-%H%M%S')"
FILE="$STATE_DIR/dispatches/dispatch-${WORKER}-${TS}.md"
[[ -e "$FILE" ]] && FILE="${FILE%.md}-$$.md"
{
  echo "# Dispatch: $WORKER"
  echo
  echo "**Worker:** $WORKER"
  echo "**Provider:** $(provider_for_role "$WORKER")"
  echo "**Timestamp:** $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "**Delivered via:** send-task.sh (file-pointer dispatch)"
  echo
  echo "---"
  echo
  printf '%s\n' "$TEXT"
} > "$FILE"

POINTER="Task: read $FILE and execute it. Report back with evidence when done."
# Chunked paste avoids flooding terminal UIs with one long paste.
offset=0
while [[ "$offset" -lt "${#POINTER}" ]]; do
  chunk="${POINTER:$offset:300}"
  printf '%s' "$chunk" | tmux load-buffer -b tmux-agentic-orch-task -
  tmux paste-buffer -b tmux-agentic-orch-task -t "$PANE" -d
  sleep 0.2
  offset=$((offset + 300))
done
sleep 0.5
tmux send-keys -t "$PANE" Enter
heartbeat "$WORKER" "task-dispatched"
echo "✓ Task dispatched to $WORKER ($PANE) — spec: $FILE"
