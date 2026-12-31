#!/usr/bin/env bash
# Idempotently ensure the orchestrator and active worker windows exist
# (four by default, five with the optional infra-engineer).
# Pane-scoped only: never kills processes or targets an unresolved pane.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"

if ! tmux has-session -t "$SESSION_NAME" 2>/dev/null; then
  echo "ERROR: session '$SESSION_NAME' is not running; run ./bootstrap.sh first" >&2
  exit 1
fi

ensure_state_dirs
for role in "${ROLES[@]}"; do
  pane="$(pane_for_role "$role")"
  if [[ -n "$pane" ]]; then
    echo "✓ $role present ($pane, provider: $(provider_for_role "$role"))"
    continue
  fi
  echo "⟳ creating missing $role window"
  tmux new-window -d -t "$SESSION_NAME" -n "$role" -c "$WORKER_DIR"
  pane="$(pane_for_role "$role")"
  [[ -n "$pane" ]] || { echo "✗ $role window resolution failed; aborting without targeting another pane" >&2; exit 1; }
  tmux select-pane -t "$pane" -T "$role"
  tmux send-keys -t "$pane" "$(launch_command_for_role "$role")" Enter
  sleep "${TMUX_AGENTIC_ORCH_START_DELAY:-2}"
  send_prompt_file "$pane" "$(prompt_file "$role")" || true
  heartbeat "$role" "ready"
done
