#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

pass() { echo "✓ $*"; }
fail() { echo "✗ $*" >&2; exit 1; }

SCRIPTS=(bootstrap.sh ensure-workers.sh restart-worker.sh lib/common.sh lib/adapter.sh
  providers/grok.sh providers/anthropic.sh providers/openai.sh providers/mock.sh
  utils/send-task.sh utils/status.sh tests/run-tests.sh)
for script in "${SCRIPTS[@]}"; do
  bash -n "$script" || fail "bash syntax: $script"
done
pass "bash syntax"

if command -v shellcheck >/dev/null 2>&1; then
  shellcheck "${SCRIPTS[@]}"
  pass "shellcheck"
else
  echo "! shellcheck not installed; bash -n used"
fi

python3 -m py_compile worker.py
rm -rf __pycache__
pass "python compile"

# --- Adapter capability contracts -------------------------------------------
for provider in grok anthropic openai mock; do
  caps="$("./providers/$provider.sh" capabilities)"
  for field in provider label interactive_cli api_fallback tool_use file_editing \
               streaming auth required_env check_command install_hint; do
    grep -q "^$field=" <<<"$caps" || fail "capabilities $provider missing $field"
  done
  grep -q "^provider=$provider$" <<<"$caps" || fail "capabilities $provider name"
done
grep -q "^interactive_cli=grok$" <<<"$(./providers/grok.sh capabilities)" || fail "grok CLI contract"
grep -q "^required_env=XAI_API_KEY$" <<<"$(./providers/grok.sh capabilities)" || fail "grok env contract"
grep -q "^required_env=ANTHROPIC_API_KEY,ANTHROPIC_MODEL$" <<<"$(./providers/anthropic.sh capabilities)" || fail "anthropic env contract"
grep -q "^required_env=OPENAI_API_KEY,OPENAI_MODEL$" <<<"$(./providers/openai.sh capabilities)" || fail "openai env contract"
pass "adapter capability contracts"

# --- Minimal PATH harness ----------------------------------------------------
# Symlink only core tools, so provider CLIs are absent unless stubbed.
tmpbin="$(mktemp -d)"
sessions_to_clean=()
state_dirs_to_clean=()
cleanup_all() {
  local s d
  for s in "${sessions_to_clean[@]:-}"; do
    [[ -n "$s" ]] && tmux kill-session -t "$s" 2>/dev/null || true
  done
  for d in "${state_dirs_to_clean[@]:-}"; do
    [[ -n "$d" ]] && rm -rf "$d"
  done
  rm -rf "$tmpbin"
}
trap cleanup_all EXIT
for tool in bash env uname dirname pwd grep awk sed cat date mkdir sleep printf head tr; do
  src="$(command -v "$tool" || true)"
  [[ -n "$src" ]] && ln -s "$src" "$tmpbin/$tool"
done
ln -s "$(command -v tmux)" "$tmpbin/tmux"
ln -s "$(command -v python3)" "$tmpbin/python3"
# Stub official CLIs so each provider check passes via the CLI route.
for cli in grok claude codex; do
  printf '#!/usr/bin/env bash\necho "%s stub 0.0.0-test"\n' "$cli" > "$tmpbin/$cli"
  chmod +x "$tmpbin/$cli"
done

# --- Bootstrap dry-run per provider -----------------------------------------
for provider in grok anthropic openai mock; do
  out="$(PATH="$tmpbin" XAI_API_KEY= ANTHROPIC_API_KEY= OPENAI_API_KEY= \
    ./bootstrap.sh --dry-run --provider "$provider" --session tmux-agentic-orchestrator-test)"
  grep -q "Topology: 1 orchestrator + 4 workers" <<<"$out" || fail "dry-run $provider topology"
  grep -q "$provider: available" <<<"$out" || fail "dry-run $provider availability"
  for role in orchestrator frontend-engineer backend-engineer ai-engineer qa; do
    grep -Eq "^[[:space:]]+$role[[:space:]].*provider=$provider$" <<<"$out" \
      || fail "dry-run $provider role $role provider"
  done
  grep -q "No packages installed and no tmux session created" <<<"$out" || fail "dry-run $provider no-change"
done
pass "bootstrap dry-run per provider"

# Default provider is grok.
out="$(PATH="$tmpbin" ./bootstrap.sh --dry-run --session tmux-agentic-orchestrator-test)"
grep -Eq "orchestrator[[:space:]].*provider=grok$" <<<"$out" || fail "default provider grok"
pass "default provider grok"

# --- Per-role mixed providers (flags and env) --------------------------------
out="$(PATH="$tmpbin" ./bootstrap.sh --dry-run --provider grok \
  --provider-for frontend-engineer=anthropic \
  --provider-for backend-engineer=openai \
  --provider-for qa=mock \
  --session tmux-agentic-orchestrator-test)"
grep -Eq "orchestrator[[:space:]].*provider=grok$" <<<"$out" || fail "mixed orchestrator"
grep -Eq "frontend-engineer[[:space:]].*provider=anthropic$" <<<"$out" || fail "mixed frontend"
grep -Eq "backend-engineer[[:space:]].*provider=openai$" <<<"$out" || fail "mixed backend"
grep -Eq "ai-engineer[[:space:]].*provider=grok$" <<<"$out" || fail "mixed ai"
grep -Eq "qa[[:space:]].*provider=mock$" <<<"$out" || fail "mixed qa"
pass "per-role mixed providers (flags)"

out="$(PATH="$tmpbin" TMUX_AGENTIC_ORCH_PROVIDER=openai TMUX_AGENTIC_ORCH_PROVIDER_QA=anthropic \
  ./bootstrap.sh --dry-run --session tmux-agentic-orchestrator-test)"
grep -Eq "orchestrator[[:space:]].*provider=openai$" <<<"$out" || fail "env global provider"
grep -Eq "qa[[:space:]].*provider=anthropic$" <<<"$out" || fail "env per-role provider"
pass "per-role mixed providers (env)"

# Optional infra-engineer: absent by default, present with flag/env/override.
out="$(PATH="$tmpbin" ./bootstrap.sh --dry-run --mock --session tmux-agentic-orchestrator-test)"
grep -q "infra-engineer" <<<"$out" && fail "infra-engineer must be absent by default"
grep -q "Topology: 1 orchestrator + 4 workers" <<<"$out" || fail "default topology label"
out="$(PATH="$tmpbin" ./bootstrap.sh --dry-run --mock --with-infra-engineer --session tmux-agentic-orchestrator-test)"
grep -q "Topology: 1 orchestrator + 5 workers" <<<"$out" || fail "infra topology label"
grep -Eq "^[[:space:]]+infra-engineer[[:space:]].*provider=mock$" <<<"$out" || fail "infra dry-run role"
out="$(PATH="$tmpbin" TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1 ./bootstrap.sh --dry-run --mock --session tmux-agentic-orchestrator-test)"
grep -Eq "^[[:space:]]+infra-engineer[[:space:]]" <<<"$out" || fail "infra env enable"
out="$(PATH="$tmpbin" ./bootstrap.sh --dry-run --provider grok --provider-for infra-engineer=openai --session tmux-agentic-orchestrator-test)"
grep -Eq "^[[:space:]]+infra-engineer[[:space:]].*provider=openai$" <<<"$out" || fail "infra provider override implies enable"
out="$(PATH="$tmpbin" TMUX_AGENTIC_ORCH_PROVIDER_INFRA_ENGINEER=anthropic ./bootstrap.sh --dry-run --provider grok --session tmux-agentic-orchestrator-test)"
grep -Eq "^[[:space:]]+infra-engineer[[:space:]].*provider=anthropic$" <<<"$out" || fail "infra env provider override"
pass "optional infra-engineer dry-run (flag/env/override)"

# Invalid provider / role fail clearly.
set +e
bad_out="$(./bootstrap.sh --dry-run --provider nope 2>&1)"; bad_status=$?
set -e
[[ "$bad_status" != "0" ]] && grep -q "unknown provider 'nope'" <<<"$bad_out" || fail "invalid provider"
set +e
bad_out="$(./bootstrap.sh --dry-run --provider-for nope=grok 2>&1)"; bad_status=$?
set -e
[[ "$bad_status" != "0" ]] && grep -q "provider-for expects" <<<"$bad_out" || fail "invalid role"
pass "invalid provider/role rejection"

# --- Missing provider failure -------------------------------------------------
# Remove CLI stubs; clear keys/models. Only selected providers are checked:
# anthropic selection must not complain about grok/openai.
rm "$tmpbin/grok" "$tmpbin/claude" "$tmpbin/codex"
set +e
missing_out="$(PATH="$tmpbin" XAI_API_KEY= ANTHROPIC_API_KEY= ANTHROPIC_MODEL= OPENAI_API_KEY= OPENAI_MODEL= \
  ./bootstrap.sh --dry-run --provider anthropic --session tmux-agentic-orchestrator-test 2>&1)"
missing_status=$?
set -e
[[ "$missing_status" == "0" ]] || fail "missing-provider dry-run status $missing_status"
grep -q "Missing components: provider-anthropic" <<<"$missing_out" || fail "missing anthropic listed"
grep -q "provider-grok" <<<"$missing_out" && fail "unselected grok should not be checked"
grep -q "does not run remote installers automatically" <<<"$missing_out" || fail "installer guardrail"
pass "missing provider dry-run (selected only)"

set +e
no_install_out="$(PATH="$tmpbin" ANTHROPIC_API_KEY= ANTHROPIC_MODEL= \
  ./bootstrap.sh --no-install --no-attach --provider anthropic --session tmux-agentic-orchestrator-test 2>&1)"
no_install_status=$?
set -e
[[ "$no_install_status" != "0" ]] || fail "missing-provider --no-install should fail"
grep -q "Missing dependencies and --no-install" <<<"$no_install_out" || fail "no-install message"
pass "missing provider --no-install failure"

# API fallback availability: key+model for anthropic/openai, key for grok.
PATH="$tmpbin" ANTHROPIC_API_KEY=test-placeholder ANTHROPIC_MODEL=test-model \
  ./providers/anthropic.sh check | grep -q "API fallback" || fail "anthropic api fallback check"
PATH="$tmpbin" OPENAI_API_KEY=test-placeholder OPENAI_MODEL=test-model \
  ./providers/openai.sh check | grep -q "API fallback" || fail "openai api fallback check"
PATH="$tmpbin" XAI_API_KEY=test-placeholder \
  ./providers/grok.sh check | grep -q "API fallback" || fail "grok api fallback check"
set +e
PATH="$tmpbin" ANTHROPIC_API_KEY=test-placeholder ANTHROPIC_MODEL= \
  ./providers/anthropic.sh check >/dev/null 2>&1
[[ $? != 0 ]] || fail "anthropic api fallback must require model"
set -e
pass "API fallback availability rules"

# --- Mock worker replies per provider ----------------------------------------
for provider in grok anthropic openai mock; do
  out="$(TMUX_AGENTIC_ORCH_MOCK=1 "./providers/$provider.sh" launch qa <<<'/status')"
  grep -q "qa: ready (mock provider, selected provider: $provider)" <<<"$out" \
    || fail "mock launch $provider"
done
pass "mock worker per provider"

# --- Secret / private-pattern scan -------------------------------------------
if grep -RInE '(xai-[A-Za-z0-9_-]{20,}|sk-ant-[A-Za-z0-9_-]{10,}|sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY|tobby-orch|/home/[^[:space:]]+|/Users/[^[:space:]]+)' \
  --exclude-dir=.tmux-agentic-orchestrator --exclude=BRIEF.md --exclude=run-tests.sh .; then
  fail "secret/private-pattern scan found matches"
fi
pass "secret/private-pattern scan"

# --- Repeatable utils, artefacts and .env guidance ---------------------------
grep -Fq 'Before repeating a manual sequence, check `utils/`' prompts/orchestrator.md || fail "orchestrator repeatable-utils guidance missing"
grep -Fq 'dispatch workers to use it rather than repeating ad hoc commands' prompts/orchestrator.md || fail "orchestrator dispatch-utils guidance missing"
for prompt in prompts/frontend-engineer.md prompts/backend-engineer.md prompts/ai-engineer.md prompts/infra-engineer.md prompts/qa.md; do
  grep -Fq 'Check `utils/` before repeating a manual sequence' "$prompt" || fail "worker repeatable-utils guidance missing: $prompt"
  grep -Fq 'flag it to the orchestrator with evidence' "$prompt" || fail "worker utils escalation guidance missing: $prompt"
  grep -Fq 'Use `artefacts/` only for deliberate, reusable, non-sensitive data' "$prompt" || fail "worker artefacts guidance missing: $prompt"
  grep -Fq 'git check-ignore .env' "$prompt" || fail "worker .env guidance missing: $prompt"
done
grep -Fq 'Use `artefacts/` for deliberate, reusable, non-sensitive data' prompts/orchestrator.md || fail "orchestrator artefacts guidance missing"
grep -Fq 'git check-ignore .env' prompts/orchestrator.md || fail "orchestrator .env guidance missing"
grep -Fq 'create or update a small tested utility in' README.md || fail "README repeatable-utils guidance missing"
grep -Fq 'Contents of `artefacts/` are gitignored by default' README.md || fail "README artefacts gitignore guidance missing"
grep -Fq 'git check-ignore .env' README.md || fail "README .env guidance missing"
grep -Fq 'Repeatable manual sequences belong in small tested utilities' docs/architecture.md || fail "architecture repeatable-utils guidance missing"
grep -Fq '`artefacts/` contents are gitignored by default' docs/architecture.md || fail "architecture artefacts guidance missing"
grep -Fq 'git check-ignore .env' docs/architecture.md || fail "architecture .env guidance missing"
grep -Fq 'Contents of `artefacts/` are gitignored by default' artefacts/README.md || fail "artefacts README gitignore guidance missing"
grep -Fq 'git add -f artefacts/<reviewed-file>' artefacts/README.md || fail "artefacts README force-add guidance missing"
grep -Fq 'Names and empty placeholders only' .env.example || fail ".env.example placeholder guidance missing"
grep -Fxq '.env' .gitignore || fail ".gitignore missing .env"
grep -Fxq '.env.*' .gitignore || fail ".gitignore missing .env.*"
grep -Fxq '!.env.example' .gitignore || fail ".gitignore missing .env.example exception"
grep -Fxq 'artefacts/*' .gitignore || fail ".gitignore missing artefacts contents"
grep -Fxq '!artefacts/README.md' .gitignore || fail ".gitignore missing artefacts README exception"
if command -v git >/dev/null 2>&1; then
  ignore_tmp="$(mktemp -d)"
  cp .gitignore "$ignore_tmp/.gitignore"
  git -C "$ignore_tmp" init -q
  git -C "$ignore_tmp" check-ignore -q .env || fail "git check-ignore .env"
  git -C "$ignore_tmp" check-ignore -q .env.local || fail "git check-ignore .env.local"
  git -C "$ignore_tmp" check-ignore -q nested/.env || fail "git check-ignore nested/.env"
  git -C "$ignore_tmp" check-ignore -q artefacts/data.json || fail "git check-ignore artefacts/data.json"
  git -C "$ignore_tmp" check-ignore -q artefacts/nested/data.json || fail "git check-ignore artefacts/nested/data.json"
  if git -C "$ignore_tmp" check-ignore -q .env.example; then fail ".env.example must not be ignored"; fi
  if git -C "$ignore_tmp" check-ignore -q artefacts/README.md; then fail "artefacts/README.md must not be ignored"; fi
  rm -rf "$ignore_tmp"
fi
pass "repeatable utils, artefacts and .env guidance"

# --- Marketing scan ----------------------------------------------------------
# Only three approved optional-tooling prompt lines may mention Pankow/Rudow.
# No Z21 or partner-evidence marketing anywhere in the public tree.
grep -Fxq -- '- If the team uses a shared task board for agent work, keep task state, blockers and evidence there as well as in dispatch files. Pankow (https://pankow.ai) is one option designed for multiple agents and workflows.' prompts/orchestrator.md \
  || fail "approved Pankow prompt line missing"
grep -Fxq -- '- When investigating production behaviour, use the team’s log observability tooling and cite the relevant log evidence. Rudow (https://rudow.ai) is one option for querying production logs from an agent workflow.' prompts/backend-engineer.md \
  || fail "approved Rudow backend prompt line missing"
grep -Fxq -- '- For incidents and deployment verification, check production logs and alerts before and after change, and record the evidence. Rudow (https://rudow.ai) is one option for agent-accessible log observability.' prompts/infra-engineer.md \
  || fail "approved Rudow infra prompt line missing"
if grep -RInE '(Z21|partner evidence|proof artefact|transformation practice|control plane)' \
  --exclude-dir=.tmux-agentic-orchestrator --exclude=BRIEF.md --exclude=run-tests.sh .; then
  fail "marketing scan found Z21/partner-evidence language"
fi
marketing_matches="$(grep -RInE '(Pankow|Rudow|pankow\.ai|rudow\.ai)' \
  --exclude-dir=.tmux-agentic-orchestrator --exclude=BRIEF.md --exclude=run-tests.sh . || true)"
marketing_count="$(printf '%s\n' "$marketing_matches" | grep -c . || true)"
[[ "$marketing_count" == "3" ]] || fail "marketing scan expected exactly 3 approved prompt mentions, found $marketing_count: $marketing_matches"
while IFS= read -r match; do
  [[ -z "$match" ]] && continue
  case "$match" in
    ./prompts/orchestrator.md:*'Pankow (https://pankow.ai) is one option designed for multiple agents and workflows.'*) ;;
    ./prompts/backend-engineer.md:*'Rudow (https://rudow.ai) is one option for querying production logs from an agent workflow.'*) ;;
    ./prompts/infra-engineer.md:*'Rudow (https://rudow.ai) is one option for agent-accessible log observability.'*) ;;
    *) fail "marketing scan found unapproved Pankow/Rudow mention: $match" ;;
  esac
done <<<"$marketing_matches"
pass "marketing scan (approved prompt mentions only)"

# --- Tmux mock topology per provider selection + mixed -----------------------
if command -v tmux >/dev/null 2>&1; then
  run_tmux_case() {
    local label="$1"; shift
    local session="grok-orch-test-$$-$label"
    local state_dir
    state_dir="$(mktemp -d)"
    sessions_to_clean+=("$session")
    state_dirs_to_clean+=("$state_dir")

    TMUX_AGENTIC_ORCH_MOCK=1 TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" TMUX_AGENTIC_ORCH_START_DELAY=0.5 \
      ./bootstrap.sh --no-attach --session "$session" "$@" \
      > "/tmp/grok-orch-bootstrap-$label.log" 2>&1 \
      || { cat "/tmp/grok-orch-bootstrap-$label.log" >&2; fail "bootstrap $label"; }

    local windows expected_windows="${EXPECTED_WINDOWS:-ai-engineer backend-engineer frontend-engineer orchestrator qa }"
    windows="$(tmux list-windows -t "$session" -F '#{window_name}' | sort | tr '\n' ' ')"
    [[ "$windows" == "$expected_windows" ]] \
      || fail "tmux windows $label: $windows (expected: $expected_windows)"
    local pane_count
    pane_count="$(tmux list-panes -s -t "$session" -F '#{pane_id}' | wc -l | tr -d ' ')"
    local expected_panes
    expected_panes="$(printf '%s' "$expected_windows" | wc -w | tr -d ' ')"
    [[ "$pane_count" == "$expected_panes" ]] || fail "tmux panes $label: $pane_count != $expected_panes"
    [[ -f "$state_dir/providers.conf" ]] || fail "providers.conf missing $label"
    echo "$session $state_dir"
  }

  for provider in grok anthropic openai mock; do
    read -r session state_dir <<<"$(run_tmux_case "$provider" --provider "$provider")"
    grep -qx "qa=$provider" "$state_dir/providers.conf" || fail "persisted provider $provider"
    TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" ./utils/status.sh \
      > "/tmp/grok-orch-status-$provider.log"
    grep -Eq "^qa[[:space:]]+$provider[[:space:]]" "/tmp/grok-orch-status-$provider.log" \
      || fail "status provider $provider"
    tmux kill-session -t "$session" 2>/dev/null || true
  done
  pass "tmux mock topology per provider selection"

  # Mixed providers: full dispatch/status/restart/ensure loop.
  read -r session state_dir <<<"$(run_tmux_case mixed --provider grok \
    --provider-for frontend-engineer=anthropic \
    --provider-for backend-engineer=openai \
    --provider-for qa=mock)"
  grep -qx "frontend-engineer=anthropic" "$state_dir/providers.conf" || fail "mixed persisted frontend"
  grep -qx "backend-engineer=openai" "$state_dir/providers.conf" || fail "mixed persisted backend"
  grep -qx "qa=mock" "$state_dir/providers.conf" || fail "mixed persisted qa"
  pass "tmux mixed-provider topology"

  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" ./utils/status.sh \
    > /tmp/grok-orch-status-mixed.log
  grep -Eq "^frontend-engineer[[:space:]]+anthropic[[:space:]]" /tmp/grok-orch-status-mixed.log \
    || fail "status mixed frontend provider"
  grep -Eq "^backend-engineer[[:space:]]+openai[[:space:]]" /tmp/grok-orch-status-mixed.log \
    || fail "status mixed backend provider"
  pass "status sweep with providers"

  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" \
    ./utils/send-task.sh qa "Synthetic test task: verify evidence loop." \
    > /tmp/grok-orch-dispatch-test.log
  grep -q "Task dispatched to qa" /tmp/grok-orch-dispatch-test.log || fail "dispatch output"
  compgen -G "$state_dir/dispatches/dispatch-qa-*.md" >/dev/null || fail "dispatch file missing"
  grep -q "Provider:.*mock" "$state_dir"/dispatches/dispatch-qa-*.md || fail "dispatch provider recorded"
  sleep 1
  qa_pane="$(tmux list-panes -s -t "$session" -F '#{pane_id} #{window_name}' | awk '$2=="qa"{print $1}')"
  tmux capture-pane -t "$qa_pane" -p -S -40 > /tmp/grok-orch-qa-pane-test.log
  grep -q "Task: read" /tmp/grok-orch-qa-pane-test.log || fail "qa pane dispatch pointer"
  grep -q "selected provider: mock" /tmp/grok-orch-qa-pane-test.log || fail "qa pane provider"
  pass "dispatch file-pointer delivery"

  # Restart/ensure in a fresh env: provider must come from persisted config.
  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" TMUX_AGENTIC_ORCH_MOCK=1 \
    TMUX_AGENTIC_ORCH_START_DELAY=0.5 ./restart-worker.sh frontend-engineer \
    > /tmp/grok-orch-restart-test.log
  grep -q "provider: anthropic" /tmp/grok-orch-restart-test.log || fail "restart persisted provider"
  grep -q "frontend-engineer restarted" /tmp/grok-orch-restart-test.log || fail "restart output"
  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" TMUX_AGENTIC_ORCH_MOCK=1 \
    ./ensure-workers.sh > /tmp/grok-orch-ensure-test.log
  grep -q "qa present" /tmp/grok-orch-ensure-test.log || fail "ensure output"
  grep -q "backend-engineer present.*provider: openai" /tmp/grok-orch-ensure-test.log \
    || fail "ensure persisted provider"
  pass "restart and ensure-workers (persisted providers)"

  # infra-engineer is not dispatchable in the default topology.
  set +e
  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" \
    ./utils/send-task.sh infra-engineer "should fail" >/dev/null 2>&1
  infra_reject_status=$?
  set -e
  [[ "$infra_reject_status" != "0" ]] || fail "infra dispatch must fail when not enabled"
  pass "infra dispatch rejected in default topology"

  tmux kill-session -t "$session" 2>/dev/null || true

  # Optional infra-engineer topology: six panes, persisted resolution.
  EXPECTED_WINDOWS="ai-engineer backend-engineer frontend-engineer infra-engineer orchestrator qa " \
    read -r session state_dir <<<"$(EXPECTED_WINDOWS="ai-engineer backend-engineer frontend-engineer infra-engineer orchestrator qa " \
      run_tmux_case infra --provider grok --with-infra-engineer \
      --provider-for infra-engineer=openai)"
  grep -qx "infra-engineer=openai" "$state_dir/providers.conf" || fail "infra persisted provider"
  pass "tmux infra-engineer topology (six panes)"

  # Fresh shell, no flag/env: persisted selection resolves infra.
  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" ./utils/status.sh \
    > /tmp/grok-orch-status-infra.log
  grep -Eq "^infra-engineer[[:space:]]+openai[[:space:]]" /tmp/grok-orch-status-infra.log \
    || fail "status infra provider (persisted)"
  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" \
    ./utils/send-task.sh infra-engineer "Synthetic test task: describe a rollback checklist." \
    > /tmp/grok-orch-dispatch-infra.log
  grep -q "Task dispatched to infra-engineer" /tmp/grok-orch-dispatch-infra.log || fail "infra dispatch output"
  compgen -G "$state_dir/dispatches/dispatch-infra-engineer-*.md" >/dev/null || fail "infra dispatch file missing"
  grep -q "Provider:.*openai" "$state_dir"/dispatches/dispatch-infra-engineer-*.md || fail "infra dispatch provider recorded"
  sleep 1
  infra_pane="$(tmux list-panes -s -t "$session" -F '#{pane_id} #{window_name}' | awk '$2=="infra-engineer"{print $1}')"
  tmux capture-pane -t "$infra_pane" -p -S -40 > /tmp/grok-orch-infra-pane-test.log
  grep -q "Task: read" /tmp/grok-orch-infra-pane-test.log || fail "infra pane dispatch pointer"
  tr '\n' ' ' < /tmp/grok-orch-infra-pane-test.log | grep -Eq "selected provider:[[:space:]]+openai" || fail "infra pane provider"
  pass "infra dispatch/status (persisted topology)"

  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" TMUX_AGENTIC_ORCH_MOCK=1 \
    TMUX_AGENTIC_ORCH_START_DELAY=0.5 ./restart-worker.sh infra-engineer \
    > /tmp/grok-orch-restart-infra.log
  grep -q "provider: openai" /tmp/grok-orch-restart-infra.log || fail "infra restart persisted provider"
  grep -q "infra-engineer restarted" /tmp/grok-orch-restart-infra.log || fail "infra restart output"
  TMUX_AGENTIC_ORCH_SESSION="$session" TMUX_AGENTIC_ORCH_STATE_DIR="$state_dir" TMUX_AGENTIC_ORCH_MOCK=1 \
    ./ensure-workers.sh > /tmp/grok-orch-ensure-infra.log
  grep -q "infra-engineer present.*provider: openai" /tmp/grok-orch-ensure-infra.log \
    || fail "infra ensure persisted provider"
  pass "infra restart and ensure-workers (persisted topology)"

  tmux kill-session -t "$session" 2>/dev/null || true
else
  echo "! tmux not installed; tmux integration tests skipped"
fi

echo "All tests passed."
