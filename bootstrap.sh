#!/usr/bin/env bash
# Bootstrap tmux-agentic-orchestrator: one orchestrator + four workers by
# default, plus an optional infra-engineer fifth worker (--with-infra-engineer).
#
# Windows:
#   orchestrator       plans, dispatches, monitors, validates
#   frontend-engineer  UI, accessibility, browser behaviour
#   backend-engineer   APIs, data, application reliability
#   infra-engineer     optional: deployment, cloud/IAM, networking,
#                      observability, backups, incidents, cost controls
#   ai-engineer        models, agents, evaluation, safety
#   qa                 test strategy, verification, release evidence
#
# Provider-neutral core with provider adapters (providers/*.sh). Grok is the
# default provider; Anthropic, OpenAI and mock are also supported,
# globally or per role.
#
# Dependency policy: detect and list missing components first, checking only
# the selected providers. Installation is prompted by default and never
# silent. Use --yes for explicit non-interactive installation, --no-install
# to fail instead, and --dry-run to print the plan.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/common.sh
source "$ROOT/lib/common.sh"

DRY_RUN=0
ATTACH=1
RESUME=0
INSTALL_MODE="prompt" # prompt | yes | no

usage() {
  cat <<'EOF'
Usage: ./bootstrap.sh [options]

Options:
  --provider NAME         Provider for every role: grok (default), anthropic,
                          openai or mock
  --provider-for R=P      Per-role provider override, repeatable, e.g.
                          --provider-for frontend-engineer=anthropic
                          --provider-for qa=grok
  --mock                  Shorthand for --provider mock
  --with-infra-engineer   Add the optional infra-engineer fifth worker
                          (deployment, cloud/IAM, networking, observability,
                          backups, incident runbooks, cost controls)
  --without-infra-engineer
                          Force the default four-worker topology
  --dry-run               Print dependency and tmux plan; change nothing
  --no-attach             Create the session and exit without attaching
  --resume                Show existing session status and attach
  --yes                   Install missing supported dependencies without prompting
  --no-install            Do not install; fail clearly if dependencies are missing
  --dir PATH              Working directory for every role
  --session NAME          tmux session name (default: tmux-agentic-orchestrator)
  --help                  Show this help

Environment:
  TMUX_AGENTIC_ORCH_PROVIDER                  Global provider (same values as --provider)
  TMUX_AGENTIC_ORCH_PROVIDER_<ROLE>           Per-role provider, e.g.
                                      TMUX_AGENTIC_ORCH_PROVIDER_FRONTEND_ENGINEER=anthropic
  TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1     Enable the optional infra-engineer
                                      worker (same as --with-infra-engineer)
  XAI_API_KEY / GROK_MODEL            Grok API fallback (model default: grok-4.7)
  ANTHROPIC_API_KEY / ANTHROPIC_MODEL Anthropic API fallback (model required)
  OPENAI_API_KEY / OPENAI_MODEL       OpenAI API fallback (model required)
  TMUX_AGENTIC_ORCH_MOCK=1                    Force mock execution for the selected
                                      providers (tests/demo; no key or CLI)

API keys are read from the environment only; never commit them.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --provider)
      TMUX_AGENTIC_ORCH_PROVIDER="${2:?--provider needs a provider name}"
      export TMUX_AGENTIC_ORCH_PROVIDER
      shift 2 ;;
    --provider-for)
      assignment="${2:?--provider-for needs ROLE=PROVIDER}"
      role_part="${assignment%%=*}"
      provider_part="${assignment#*=}"
      if [[ "$assignment" != *=* ]] || ! is_known_role "$role_part"; then
        echo "ERROR: --provider-for expects ROLE=PROVIDER with ROLE one of: ${ALL_ROLES[*]}" >&2
        exit 2
      fi
      env_name="$(role_provider_env_name "$role_part")"
      export "$env_name=$provider_part"
      # A provider override for the optional role implies enabling it.
      if [[ "$role_part" == "infra-engineer" ]]; then
        export TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1
        ROLES=("${ALL_ROLES[@]}"); WORKERS=("${ALL_WORKERS[@]}")
      fi
      shift 2 ;;
    --mock) TMUX_AGENTIC_ORCH_PROVIDER="mock"; export TMUX_AGENTIC_ORCH_PROVIDER; shift ;;
    --with-infra-engineer)
      export TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1
      ROLES=("${ALL_ROLES[@]}"); WORKERS=("${ALL_WORKERS[@]}")
      shift ;;
    --without-infra-engineer)
      export TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=0
      ROLES=("${BASE_ROLES[@]}"); WORKERS=("${BASE_WORKERS[@]}")
      shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --no-attach) ATTACH=0; shift ;;
    --resume) RESUME=1; shift ;;
    --yes) INSTALL_MODE="yes"; shift ;;
    --no-install) INSTALL_MODE="no"; shift ;;
    --dir) WORKER_DIR="${2:?--dir needs a path}"; shift 2 ;;
    --session) SESSION_NAME="${2:?--session needs a name}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "ERROR: unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

# A fresh bootstrap is opt-in for infra-engineer: ignore any persisted
# topology from an earlier session unless the flag/env/provider override
# asked for it. --resume keeps the persisted topology so status matches.
if [[ "$RESUME" != "1" && -z "${TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER:-}" && -z "${TMUX_AGENTIC_ORCH_PROVIDER_INFRA_ENGINEER:-}" ]]; then
  export TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=0
  ROLES=("${BASE_ROLES[@]}"); WORKERS=("${BASE_WORKERS[@]}")
fi

export TMUX_AGENTIC_ORCH_SESSION="$SESSION_NAME" TMUX_AGENTIC_ORCH_DIR="$WORKER_DIR" TMUX_AGENTIC_ORCH_STATE_DIR="$STATE_DIR"
validate_provider_selection

log() { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*" >&2; }
err() { printf '  ✗ %s\n' "$*" >&2; }
phase() { printf '\n%s\n  ────────────────────────────────\n' "$1"; }

detect_platform() {
  OS_NAME="$(uname -s)"
  PACKAGE_MANAGER=""
  case "$OS_NAME" in
    Darwin)
      command -v brew >/dev/null 2>&1 && PACKAGE_MANAGER="brew"
      ;;
    Linux)
      if command -v apt-get >/dev/null 2>&1; then PACKAGE_MANAGER="apt-get"
      elif command -v dnf >/dev/null 2>&1; then PACKAGE_MANAGER="dnf"
      elif command -v pacman >/dev/null 2>&1; then PACKAGE_MANAGER="pacman"
      elif command -v apk >/dev/null 2>&1; then PACKAGE_MANAGER="apk"
      fi
      ;;
  esac
}

package_name() {
  local component="$1"
  case "$PACKAGE_MANAGER:$component" in
    brew:tmux) echo tmux ;;
    brew:python3) echo python ;;
    apt-get:tmux) echo tmux ;;
    apt-get:python3) echo python3 ;;
    dnf:tmux) echo tmux ;;
    dnf:python3) echo python3 ;;
    pacman:tmux) echo tmux ;;
    pacman:python3) echo python ;;
    apk:tmux) echo tmux ;;
    apk:python3) echo python3 ;;
    *) return 1 ;;
  esac
}

install_component() {
  local component="$1" package
  package="$(package_name "$component")" || return 1
  echo "Installing $component via $PACKAGE_MANAGER (package: $package)..."
  case "$PACKAGE_MANAGER" in
    brew) brew install "$package" ;;
    apt-get) sudo apt-get update && sudo apt-get install -y "$package" ;;
    dnf) sudo dnf install -y "$package" ;;
    pacman) sudo pacman -Sy --noconfirm "$package" ;;
    apk) sudo apk add "$package" ;;
    *) return 1 ;;
  esac
}

version_of() {
  case "$1" in
    tmux) tmux -V 2>/dev/null || true ;;
    python3) python3 --version 2>&1 || true ;;
  esac
}

check_dependencies() {
  phase "Dependency check"
  detect_platform
  echo "  Platform: $OS_NAME"
  echo "  Package manager: ${PACKAGE_MANAGER:-none detected}"

  local missing=() component
  for component in tmux python3; do
    if command -v "$component" >/dev/null 2>&1; then
      log "$component found ($(version_of "$component"))"
    else
      warn "$component missing"
      missing+=("$component")
    fi
  done

  # Check only the providers actually selected across the active roles.
  local provider check_output
  while IFS= read -r provider; do
    if check_output="$("$(adapter_path "$provider")" check 2>&1)"; then
      log "$check_output"
    else
      warn "$check_output"
      missing+=("provider-$provider")
    fi
  done < <(selected_providers)

  if [[ ${#missing[@]} -eq 0 ]]; then
    return 0
  fi

  echo "  Missing components: ${missing[*]}"

  if [[ "$DRY_RUN" == "1" ]]; then
    for component in "${missing[@]}"; do
      if [[ "$component" == provider-* ]]; then
        echo "  [dry-run] Would ask user to install the ${component#provider-} CLI or set its API key/model environment variables; bootstrap does not run remote installers automatically."
      elif [[ -n "$PACKAGE_MANAGER" ]]; then
        echo "  [dry-run] Would prompt to install $component via $PACKAGE_MANAGER (package: $(package_name "$component"))"
      else
        echo "  [dry-run] Cannot install $component automatically: no supported package manager detected."
      fi
    done
    return 0
  fi

  if [[ "$INSTALL_MODE" == "no" ]]; then
    err "Missing dependencies and --no-install was supplied: ${missing[*]}"
    return 1
  fi

  for component in "${missing[@]}"; do
    if [[ "$component" == provider-* ]]; then
      err "Cannot install the ${component#provider-} provider automatically. Follow its adapter check guidance above, or rerun with --provider mock."
      return 1
    fi
    if [[ -z "$PACKAGE_MANAGER" ]]; then
      err "Cannot install $component: no supported package manager detected on $OS_NAME. Install tmux and Python 3 manually, then rerun."
      return 1
    fi
    if [[ "$INSTALL_MODE" == "prompt" ]]; then
      if [[ ! -t 0 ]]; then
        err "Missing $component and stdin is not interactive. Rerun with --yes to install via $PACKAGE_MANAGER, or install it manually."
        return 1
      fi
      read -r -p "Install $component via $PACKAGE_MANAGER? [y/N] " answer
      if [[ ! "$answer" =~ ^[Yy]$ ]]; then
        err "Installation declined for $component; bootstrap cannot continue."
        return 1
      fi
    fi
    if ! install_component "$component"; then
      err "Failed to install $component via $PACKAGE_MANAGER."
      return 1
    fi
    hash -r
    if ! command -v "$component" >/dev/null 2>&1; then
      err "$component still not on PATH after installation."
      return 1
    fi
    log "$component installed ($(version_of "$component"))"
  done
}

print_plan() {
  phase "Session plan"
  echo "  Session: $SESSION_NAME"
  echo "  Working directory: $WORKER_DIR"
  echo "  State directory: $STATE_DIR"
  echo "  Topology: $(topology_label)"
  echo "  Default provider: grok (override with --provider / --provider-for)"
  local role
  for role in "${ROLES[@]}"; do
    printf '    %-18s %-24s provider=%s\n' "$role" "$(role_label "$role")" "$(provider_for_role "$role")"
  done
}

create_session() {
  ensure_state_dirs
  write_provider_config
  if tmux has-session -t "$SESSION_NAME" 2>/dev/null; then
    err "tmux session '$SESSION_NAME' already exists. Use --resume, ./utils/status.sh, or kill it explicitly: tmux kill-session -t '$SESSION_NAME'"
    return 1
  fi

  phase "Creating tmux session"
  local first=1 role pane
  for role in "${ROLES[@]}"; do
    if [[ "$first" == "1" ]]; then
      tmux new-session -d -s "$SESSION_NAME" -n "$role" -c "$WORKER_DIR"
      first=0
    else
      tmux new-window -d -t "$SESSION_NAME" -n "$role" -c "$WORKER_DIR"
    fi
    pane="$(pane_for_role "$role")"
    [[ -n "$pane" ]] || { err "Could not resolve pane for $role"; return 1; }
    tmux select-pane -t "$pane" -T "$role"
    tmux send-keys -t "$pane" "$(launch_command_for_role "$role")" Enter
    heartbeat "$role" "starting"
    log "$role window created ($pane, provider: $(provider_for_role "$role"))"
  done

  tmux set-option -t "$SESSION_NAME" mouse on >/dev/null
  tmux set-option -t "$SESSION_NAME" window-status-format ' #{window_name} ' >/dev/null
  tmux set-option -t "$SESSION_NAME" window-status-current-format ' #{window_name} ' >/dev/null

  # Give TUIs/workers a moment to start, then paste role prompts. The mock and
  # API workers accept pasted multi-line prompts; provider TUIs do too.
  sleep "${TMUX_AGENTIC_ORCH_START_DELAY:-2}"
  phase "Sending role prompts"
  for role in "${ROLES[@]}"; do
    pane="$(pane_for_role "$role")"
    if send_prompt_file "$pane" "$(prompt_file "$role")"; then
      heartbeat "$role" "ready"
      log "$role prompt sent"
    else
      warn "$role prompt could not be sent; send prompts/$role.md manually"
      heartbeat "$role" "prompt-failed"
    fi
  done
  tmux select-window -t "$SESSION_NAME:orchestrator"
}

check_dependencies
print_plan

if [[ "$DRY_RUN" == "1" ]]; then
  echo
  echo "[dry-run] No packages installed and no tmux session created."
  exit 0
fi

if [[ "$RESUME" == "1" ]]; then
  tmux has-session -t "$SESSION_NAME" 2>/dev/null || { err "No session '$SESSION_NAME' to resume"; exit 1; }
  "$ROOT/utils/status.sh"
  exec tmux attach -t "$SESSION_NAME"
fi

create_session
echo
log "Session '$SESSION_NAME' ready: ${ROLES[*]}"
echo "  Status: ./utils/status.sh"
echo "  Dispatch: ./utils/send-task.sh qa \"Verify the demo\""
echo "  Attach: tmux attach -t '$SESSION_NAME'"

if [[ "$ATTACH" == "1" ]]; then
  exec tmux attach -t "$SESSION_NAME"
fi
