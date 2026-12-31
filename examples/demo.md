# Synthetic demo

Runs the default 1+4 topology, provider selection, dispatch and status
without a live provider key.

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

Grok is the default provider. Override individual roles like this:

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

## Optional infra-engineer demo

Production deployments can add the infra-engineer fifth worker:

```bash
./bootstrap.sh --mock --no-attach --with-infra-engineer
./utils/status.sh   # six roles, including infra-engineer
./utils/send-task.sh infra-engineer "Synthetic demo: describe a deployment rollback checklist and save evidence under .tmux-agentic-orchestrator/artifacts/."
./restart-worker.sh infra-engineer
./ensure-workers.sh
```

The topology is persisted in the state directory, so the utility scripts
above resolve infra-engineer in a fresh shell without repeating the flag.
Without `--with-infra-engineer`, bootstrap creates the default five
windows and `infra-engineer` is not dispatchable.

Expected result:

- Five tmux windows: orchestrator, frontend-engineer, backend-engineer,
  ai-engineer, qa.
- Provider per role in the session plan, status output, heartbeat JSON and
  dispatch files.
- Four dispatch files under `.tmux-agentic-orchestrator/dispatches/`.
- Persisted selection in `.tmux-agentic-orchestrator/providers.conf`.
- Worker panes show mock acknowledgements in mock execution, or provider
  CLI/API responses in live mode.
