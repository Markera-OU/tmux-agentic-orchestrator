#!/usr/bin/env bash
# Status/heartbeat sweep for the active topology (1+4 by default, 1+5
# with the optional infra-engineer; resolved from env/persisted selection).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$ROOT/lib/common.sh"

if ! tmux has-session -t "$SESSION_NAME" 2>/dev/null; then
  echo "Session '$SESSION_NAME' is not running."
  exit 1
fi

printf '%-18s %-10s %-10s %-18s %s\n' "ROLE" "PROVIDER" "PANE" "COMMAND" "LAST HEARTBEAT"
for role in "${ROLES[@]}"; do
  pane="$(pane_for_role "$role")"
  if [[ -z "$pane" ]]; then
    printf '%-18s %-10s %-10s %-18s %s\n' "$role" "$(provider_for_role "$role")" "missing" "-" "-"
    continue
  fi
  command_name="$(tmux list-panes -t "$pane" -F '#{pane_current_command}' 2>/dev/null | head -1)"
  heartbeat_file="$STATE_DIR/status/$role.json"
  heartbeat_text="-"
  [[ -f "$heartbeat_file" ]] && heartbeat_text="$(cat "$heartbeat_file")"
  printf '%-18s %-10s %-10s %-18s %s\n' "$role" "$(provider_for_role "$role")" "$pane" "${command_name:-unknown}" "$heartbeat_text"
done
