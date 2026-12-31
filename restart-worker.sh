#!/usr/bin/env bash
# Restart one role pane with a fresh provider worker session.
# infra-engineer resolves when enabled at bootstrap (persisted selection)
# or via TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1.
# Provider resolves from env override, else the persisted bootstrap selection.
# Safety: exact session + exact window name only; respawn is pane-scoped.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"

ROLE="${1:-}"
if [[ -z "$ROLE" ]] || ! is_role "$ROLE"; then
  echo "ERROR: role must be one of: ${ROLES[*]}" >&2
  exit 2
fi
pane="$(pane_for_role "$ROLE")"
[[ -n "$pane" ]] || { echo "ERROR: role '$ROLE' not found in session '$SESSION_NAME'" >&2; exit 1; }

echo "Restarting $ROLE in pane $pane (provider: $(provider_for_role "$ROLE"))"
tmux respawn-pane -k -t "$pane" -c "$WORKER_DIR" "$(launch_command_for_role "$ROLE")"
sleep "${TMUX_AGENTIC_ORCH_START_DELAY:-2}"
send_prompt_file "$pane" "$(prompt_file "$ROLE")" || true
heartbeat "$ROLE" "ready"
echo "✓ $ROLE restarted"
