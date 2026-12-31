# Synthetic demo

Goal: prove the fixed 1+4 topology, provider selection, dispatch, status and
evidence loop without customer data or a live provider key.

## Mock demo (default shape, no key or CLI)

```bash
./bootstrap.sh --mock --no-attach
./utils/status.sh
./utils/send-task.sh frontend-engineer "Synthetic demo: describe one accessibility check for a landing page and save evidence under .tmux-agentic-orchestrator/artifacts/."
./utils/send-task.sh backend-engineer "Synthetic demo: describe one API health-check contract and save evidence under .tmux-agentic-orchestrator/artifacts/."
./utils/send-task.sh ai-engineer "Synthetic demo: describe one evaluation check for an agent workflow and save evidence under .tmux-agentic-orchestrator/artifacts/."
./utils/send-task.sh qa "Synthetic demo: verify the three worker handoffs and report exact evidence paths."
./utils/status.sh
tmux attach -t tmux-agentic-orchestrator
```

## Mixed-provider demo

Grok stays the default and headline provider; override individual roles:

```bash
./bootstrap.sh --dry-run \
  --provider grok \
  --provider-for frontend-engineer=anthropic \
  --provider-for backend-engineer=openai \
  --provider-for qa=grok

# Same selection, mock execution (no keys or CLIs needed):
TMUX_AGENTIC_ORCH_MOCK=1 ./bootstrap.sh --no-attach \
  --provider grok \
  --provider-for frontend-engineer=anthropic \
  --provider-for backend-engineer=openai \
  --provider-for qa=grok
./utils/status.sh   # provider column shows the mixed selection
```

For live mixed execution, install each selected provider's official CLI or
set its API key/model environment variables, then run the same bootstrap
without `TMUX_AGENTIC_ORCH_MOCK=1`. Bootstrap checks only the selected providers.

Expected evidence:

- Five tmux windows: orchestrator, frontend-engineer, backend-engineer,
  ai-engineer, qa.
- Provider per role in the session plan, status output, heartbeat JSON and
  dispatch files.
- Four dispatch files under `.tmux-agentic-orchestrator/dispatches/`.
- Persisted selection in `.tmux-agentic-orchestrator/providers.conf`.
- Worker panes show mock acknowledgements in mock execution, or provider
  CLI/API responses in live mode.
