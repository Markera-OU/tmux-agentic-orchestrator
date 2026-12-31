#!/usr/bin/env bash
# Shared provider-adapter implementation.
#
# Each providers/<name>.sh sets the PROVIDER_* contract variables below and
# sources this file. Adapter commands:
#   capabilities   print the capability contract as key=value lines
#   check          print availability; exit 0 when a route is usable
#   launch ROLE    exec the provider for one role (tmux pane process)
#
# Contract variables:
#   PROVIDER_NAME           grok | anthropic | openai | mock
#   PROVIDER_LABEL          human-readable name
#   PROVIDER_CLI            official interactive CLI command, or empty
#   PROVIDER_CLI_LABEL      human-readable CLI name
#   PROVIDER_API_KEY_ENV    API key environment variable, or empty
#   PROVIDER_MODEL_ENV      model environment variable, or empty
#   PROVIDER_MODEL_REQUIRED 1 when the API fallback needs an explicit model
#   PROVIDER_AUTH           auth method summary
#   PROVIDER_INSTALL_HINT   manual install guidance (never auto-run)
#   PROVIDER_CHECK_COMMAND  command a user can run to verify the CLI

ADAPTER_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

adapter_capabilities() {
  local required_env="${PROVIDER_API_KEY_ENV:-none}"
  if [[ "${PROVIDER_MODEL_REQUIRED:-0}" == "1" ]]; then
    required_env="$required_env,$PROVIDER_MODEL_ENV"
  fi
  cat <<EOF
provider=$PROVIDER_NAME
label=$PROVIDER_LABEL
interactive_cli=${PROVIDER_CLI:-none}
interactive_cli_label=${PROVIDER_CLI_LABEL:-none}
api_fallback=$([[ -n "${PROVIDER_API_KEY_ENV:-}" ]] && echo yes || echo no)
tool_use=${PROVIDER_TOOL_USE:-cli-only}
file_editing=${PROVIDER_FILE_EDITING:-cli-only}
streaming=yes
auth=$PROVIDER_AUTH
required_env=$required_env
optional_env=${PROVIDER_MODEL_ENV:-none}
check_command=$PROVIDER_CHECK_COMMAND
install_hint=$PROVIDER_INSTALL_HINT
EOF
}

# Echoes the usable route: cli | api | mock. Returns 1 when unavailable.
adapter_route() {
  if [[ "$PROVIDER_NAME" == "mock" || "${TMUX_AGENTIC_ORCH_MOCK:-0}" == "1" ]]; then
    echo "mock"
    return 0
  fi
  if [[ -n "${PROVIDER_CLI:-}" ]] && command -v "$PROVIDER_CLI" >/dev/null 2>&1; then
    echo "cli"
    return 0
  fi
  if [[ -n "${PROVIDER_API_KEY_ENV:-}" && -n "${!PROVIDER_API_KEY_ENV:-}" ]]; then
    if [[ "${PROVIDER_MODEL_REQUIRED:-0}" == "1" && -z "${!PROVIDER_MODEL_ENV:-}" ]]; then
      return 1
    fi
    echo "api"
    return 0
  fi
  return 1
}

adapter_check() {
  local route
  if route="$(adapter_route)"; then
    case "$route" in
      mock) echo "$PROVIDER_NAME: available (mock execution; no CLI or API key required)" ;;
      cli)
        local version
        version="$("$PROVIDER_CLI" --version 2>/dev/null | head -1 || true)"
        echo "$PROVIDER_NAME: available (official CLI '$PROVIDER_CLI'${version:+ — $version})"
        ;;
      api) echo "$PROVIDER_NAME: available (API fallback via $PROVIDER_API_KEY_ENV; chat-only, no shell/file tools)" ;;
    esac
    return 0
  fi
  local model_hint=""
  [[ "${PROVIDER_MODEL_REQUIRED:-0}" == "1" ]] && model_hint=" and $PROVIDER_MODEL_ENV"
  echo "$PROVIDER_NAME: missing — install the official CLI ($PROVIDER_CHECK_COMMAND to verify), or set $PROVIDER_API_KEY_ENV$model_hint for the API fallback, or use --provider mock. Install guidance: $PROVIDER_INSTALL_HINT"
  return 1
}

adapter_launch() {
  local role="${1:-${TMUX_AGENTIC_ORCH_ROLE:-qa}}" route
  export TMUX_AGENTIC_ORCH_ROLE="$role" TMUX_AGENTIC_ORCH_PROVIDER="$PROVIDER_NAME"
  if ! route="$(adapter_route)"; then
    adapter_check >&2
    echo "ERROR: provider '$PROVIDER_NAME' unavailable for role '$role'." >&2
    exit 1
  fi
  case "$route" in
    mock) exec python3 "$ADAPTER_ROOT/worker.py" "$role" --provider "$PROVIDER_NAME" --mock ;;
    cli) exec "$PROVIDER_CLI" ;;
    api) exec python3 "$ADAPTER_ROOT/worker.py" "$role" --provider "$PROVIDER_NAME" ;;
  esac
}

adapter_main() {
  local command="${1:-check}"
  case "$command" in
    capabilities) adapter_capabilities ;;
    check) adapter_check ;;
    launch) shift; adapter_launch "${1:-}" ;;
    *)
      echo "Usage: providers/$PROVIDER_NAME.sh {capabilities|check|launch ROLE}" >&2
      exit 2
      ;;
  esac
}
