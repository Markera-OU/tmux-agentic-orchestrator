#!/usr/bin/env bash
# Provider-neutral core configuration for tmux-agentic-orchestrator.
# Default topology: one orchestrator and four workers. An optional
# infra-engineer fifth worker can be enabled for production deployments.
# Grok is the default provider; Anthropic, OpenAI and mock are adapters.

ORCH_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SESSION_NAME="${TMUX_AGENTIC_ORCH_SESSION:-tmux-agentic-orchestrator}"
WORKER_DIR="${TMUX_AGENTIC_ORCH_DIR:-$ORCH_ROOT}"
STATE_DIR="${TMUX_AGENTIC_ORCH_STATE_DIR:-$ORCH_ROOT/.tmux-agentic-orchestrator}"
PROMPTS_DIR="$ORCH_ROOT/prompts"
PROVIDERS_DIR="$ORCH_ROOT/providers"

BASE_ROLES=("orchestrator" "frontend-engineer" "backend-engineer" "ai-engineer" "qa")
BASE_WORKERS=("frontend-engineer" "backend-engineer" "ai-engineer" "qa")
ALL_ROLES=("orchestrator" "frontend-engineer" "backend-engineer" "ai-engineer" "infra-engineer" "qa")
ALL_WORKERS=("frontend-engineer" "backend-engineer" "ai-engineer" "infra-engineer" "qa")
PROVIDERS=("grok" "anthropic" "openai" "mock")
DEFAULT_PROVIDER="grok"

provider_config_file() { echo "$STATE_DIR/providers.conf"; }

# Optional infra-engineer resolution: explicit env flag wins; a per-role
# provider override for infra-engineer implies enabling it; otherwise the
# persisted bootstrap selection decides (providers.conf contains an
# infra-engineer line only when bootstrap created that window), so
# status/send-task/restart/ensure in a fresh shell match the session.
infra_engineer_enabled() {
  case "${TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER:-}" in
    1|true|yes|on) return 0 ;;
    0|false|no|off) return 1 ;;
  esac
  [[ -n "${TMUX_AGENTIC_ORCH_PROVIDER_INFRA_ENGINEER:-}" ]] && return 0
  local file; file="$(provider_config_file)"
  [[ -f "$file" ]] && grep -q '^infra-engineer=' "$file"
}

if infra_engineer_enabled; then
  ROLES=("${ALL_ROLES[@]}")
  WORKERS=("${ALL_WORKERS[@]}")
else
  ROLES=("${BASE_ROLES[@]}")
  WORKERS=("${BASE_WORKERS[@]}")
fi

topology_label() {
  if infra_engineer_enabled; then
    echo "1 orchestrator + 5 workers (including optional infra-engineer)"
  else
    echo "1 orchestrator + 4 workers"
  fi
}

role_label() {
  case "$1" in
    orchestrator) echo "Orchestrator" ;;
    frontend-engineer) echo "Frontend engineer" ;;
    backend-engineer) echo "Backend engineer" ;;
    ai-engineer) echo "AI engineer" ;;
    infra-engineer) echo "Infrastructure engineer" ;;
    qa) echo "QA" ;;
    *) return 1 ;;
  esac
}

is_role() {
  local candidate="$1" role
  for role in "${ROLES[@]}"; do [[ "$role" == "$candidate" ]] && return 0; done
  return 1
}

is_worker() {
  local candidate="$1" role
  for role in "${WORKERS[@]}"; do [[ "$role" == "$candidate" ]] && return 0; done
  return 1
}

is_known_role() {
  local candidate="$1" role
  for role in "${ALL_ROLES[@]}"; do [[ "$role" == "$candidate" ]] && return 0; done
  return 1
}

is_provider() {
  local candidate="$1" provider
  for provider in "${PROVIDERS[@]}"; do [[ "$provider" == "$candidate" ]] && return 0; done
  return 1
}

# Environment variable holding a per-role provider override, e.g.
# TMUX_AGENTIC_ORCH_PROVIDER_FRONTEND_ENGINEER=anthropic
role_provider_env_name() {
  local role="$1"
  printf 'TMUX_AGENTIC_ORCH_PROVIDER_%s' "$(printf '%s' "$role" | tr 'a-z-' 'A-Z_')"
}

# Persisted selection written by bootstrap, so status/restart/ensure in a
# fresh shell resolve the same providers. Parsed with a strict whitelist;
# the file is never sourced.
persisted_provider_for_role() {
  local role="$1" file key value
  file="$(provider_config_file)"
  [[ -f "$file" ]] || return 1
  while IFS='=' read -r key value; do
    if [[ "$key" == "$role" ]] && is_provider "$value"; then
      printf '%s' "$value"
      return 0
    fi
  done < "$file"
  return 1
}

# Resolution order: per-role env/flag > global env/flag > persisted
# bootstrap selection > grok default.
provider_for_role() {
  local role="$1" env_name value
  env_name="$(role_provider_env_name "$role")"
  value="${!env_name:-}"
  if [[ -n "$value" ]]; then printf '%s' "$value"; return 0; fi
  if [[ -n "${TMUX_AGENTIC_ORCH_PROVIDER:-}" ]]; then printf '%s' "$TMUX_AGENTIC_ORCH_PROVIDER"; return 0; fi
  if value="$(persisted_provider_for_role "$role")"; then printf '%s' "$value"; return 0; fi
  printf '%s' "$DEFAULT_PROVIDER"
}

validate_provider_selection() {
  local role provider
  if [[ -n "${TMUX_AGENTIC_ORCH_PROVIDER:-}" ]] && ! is_provider "$TMUX_AGENTIC_ORCH_PROVIDER"; then
    echo "ERROR: unknown provider '$TMUX_AGENTIC_ORCH_PROVIDER' (expected: ${PROVIDERS[*]})" >&2
    return 1
  fi
  for role in "${ROLES[@]}"; do
    provider="$(provider_for_role "$role")"
    if ! is_provider "$provider"; then
      echo "ERROR: unknown provider '$provider' for role '$role' (expected: ${PROVIDERS[*]})" >&2
      return 1
    fi
  done
}

# Unique providers across the active roles, in role order.
selected_providers() {
  local role provider seen=" "
  for role in "${ROLES[@]}"; do
    provider="$(provider_for_role "$role")"
    case "$seen" in
      *" $provider "*) ;;
      *) seen="$seen$provider "; printf '%s\n' "$provider" ;;
    esac
  done
}

adapter_path() { echo "$PROVIDERS_DIR/$1.sh"; }

prompt_file() { echo "$PROMPTS_DIR/$1.md"; }

ensure_state_dirs() {
  mkdir -p "$STATE_DIR/dispatches" "$STATE_DIR/artifacts" "$STATE_DIR/logs" "$STATE_DIR/status"
}

write_provider_config() {
  ensure_state_dirs
  local role
  : > "$(provider_config_file)"
  for role in "${ROLES[@]}"; do
    printf '%s=%s\n' "$role" "$(provider_for_role "$role")" >> "$(provider_config_file)"
  done
}

pane_for_role() {
  local role="$1"
  tmux list-panes -s -t "$SESSION_NAME" -F '#{pane_id} #{window_name}' 2>/dev/null \
    | awk -v role="$role" '$2 == role {print $1; exit}'
}

window_exists() {
  tmux list-windows -t "$SESSION_NAME" -F '#{window_name}' 2>/dev/null | grep -qxF "$1"
}

launch_command_for_role() {
  local role="$1" provider env_name
  provider="$(provider_for_role "$role")"
  env_name="$(role_provider_env_name "$role")"
  local infra_flag=0; infra_engineer_enabled && infra_flag=1
  printf 'cd %q && TMUX_AGENTIC_ORCH_ROLE=%q TMUX_AGENTIC_ORCH_SESSION=%q TMUX_AGENTIC_ORCH_STATE_DIR=%q TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=%q TMUX_AGENTIC_ORCH_MOCK=%q TMUX_AGENTIC_ORCH_PROVIDER=%q %s=%q %q launch %q' \
    "$WORKER_DIR" "$role" "$SESSION_NAME" "$STATE_DIR" "$infra_flag" "${TMUX_AGENTIC_ORCH_MOCK:-0}" "$provider" \
    "$env_name" "$provider" "$(adapter_path "$provider")" "$role"
}

send_prompt_file() {
  local pane="$1" file="$2" buffer="tmux-agentic-orch-prompt-$$-$RANDOM"
  [[ -n "$pane" && -f "$file" ]] || return 1
  tmux load-buffer -b "$buffer" "$file"
  tmux paste-buffer -b "$buffer" -t "$pane" -d
  sleep "${TMUX_AGENTIC_ORCH_PASTE_DELAY:-0.4}"
  tmux send-keys -t "$pane" Enter
}

heartbeat() {
  local role="$1" state="${2:-ready}"
  ensure_state_dirs
  printf '{"role":"%s","provider":"%s","state":"%s","updated_at":"%s"}\n' \
    "$role" "$(provider_for_role "$role")" "$state" \
    "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" > "$STATE_DIR/status/$role.json"
}
