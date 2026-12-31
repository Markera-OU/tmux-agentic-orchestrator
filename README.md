# tmux-agentic-orchestrator

A barebones tmux multi-agent orchestrator with a provider-neutral core and
provider adapters. **Grok is the default provider**; Anthropic, OpenAI and a
deterministic mock are also supported, globally or per role.

Default topology: **one orchestrator and four workers**. An optional
fifth worker, `infra-engineer`, can be added for production deployments
where infrastructure is a distinct failure domain from application code.

| tmux window | Role |
|---|---|
| `orchestrator` | Plans, dispatches, monitors, validates |
| `frontend-engineer` | UI, accessibility, browser behaviour |
| `backend-engineer` | APIs, data, application reliability |
| `ai-engineer` | Models, agents, evaluation, safety |
| `infra-engineer` | Optional: deployment, cloud/IAM, networking, observability, backups, incident runbooks, cost controls |
| `qa` | Test strategy, verification, release evidence |

Enable the optional worker at bootstrap:

```bash
./bootstrap.sh --with-infra-engineer
# or
TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1 ./bootstrap.sh
```

The selection is persisted in the state directory, so `status.sh`,
`send-task.sh`, `restart-worker.sh` and `ensure-workers.sh` in a fresh
shell resolve the same topology. A provider override for the role
(`--provider-for infra-engineer=...`) also enables it. Production
changes require explicit human approval; see
[`prompts/infra-engineer.md`](prompts/infra-engineer.md).

Each role runs in its own tmux window with a role prompt from `prompts/`.
The orchestrator dispatches task files to workers, workers write their
output and status under a local state directory, and you can attach to the
tmux session at any time to watch or intervene.

Provider names describe compatibility only. This project is not affiliated
with or endorsed by xAI, Anthropic or OpenAI.

## Prerequisites

- macOS or Linux
- `tmux`
- Python 3
- Bash
- For each selected live provider, one of:
  - its official interactive CLI, signed in; or
  - its API key, plus a model name where required, for the chat-only API
    fallback

Provider routes:

| Provider | Interactive CLI | API fallback |
|---|---|---|
| `grok` (default) | Grok Build CLI (`grok`) | `XAI_API_KEY`; `GROK_MODEL` optional |
| `anthropic` | Claude Code CLI (`claude`) | `ANTHROPIC_API_KEY` and `ANTHROPIC_MODEL` |
| `openai` | Codex CLI (`codex`) | `OPENAI_API_KEY` and `OPENAI_MODEL` |
| `mock` | none | deterministic local worker; no key or CLI |

Tool use and file editing are **CLI-only**. API fallbacks are intentionally
chat-only streaming workers; they do not execute shell commands or edit files.

## Clone

```bash
git clone https://github.com/Markera-OU/tmux-agentic-orchestrator.git
cd tmux-agentic-orchestrator
```

If executable bits were not preserved by your download or checkout method,
either restore them:

```bash
chmod +x bootstrap.sh ensure-workers.sh restart-worker.sh \
  providers/*.sh utils/*.sh tests/run-tests.sh
```

or invoke scripts through Bash, for example `bash bootstrap.sh --dry-run`.

## First run: mock demo

Start here. The mock demo needs no provider CLI or API key and proves the
default 1+4 topology, dispatch, status and evidence loop.

```bash
# Inspect dependencies and the exact session plan without changing anything
./bootstrap.sh --dry-run --mock

# Create the session without attaching
./bootstrap.sh --mock --no-attach

# Check the five roles
./utils/status.sh

# Dispatch bounded synthetic tasks
./utils/send-task.sh frontend-engineer "Describe one accessibility check for a landing page and save evidence under .tmux-agentic-orchestrator/artifacts/."
./utils/send-task.sh backend-engineer "Describe one API health-check contract and save evidence under .tmux-agentic-orchestrator/artifacts/."
./utils/send-task.sh ai-engineer "Describe one evaluation check for an agent workflow and save evidence under .tmux-agentic-orchestrator/artifacts/."
./utils/send-task.sh qa "Verify the three worker handoffs and report exact evidence paths."

./utils/status.sh
tmux attach -t tmux-agentic-orchestrator
```

Detach from tmux with `Ctrl-b` then `d`. Stop the session with:

```bash
tmux kill-session -t tmux-agentic-orchestrator
```

See [`examples/demo.md`](examples/demo.md) for the full synthetic demo,
including a mixed-provider configuration.

## Bootstrap dependency behaviour

Bootstrap checks only the providers you selected, lists anything missing,
and prompts before installing `tmux` or Python 3 through a detected package
manager. It never silently installs system packages and never runs remote
provider installers automatically.

```bash
./bootstrap.sh --dry-run     # print dependency/session plan only; change nothing
./bootstrap.sh               # prompt before installing supported dependencies
./bootstrap.sh --yes         # explicitly allow supported dependency installation
./bootstrap.sh --no-install  # fail clearly instead of installing
```

Supported package managers: Homebrew on macOS; `apt-get`, `dnf`, `pacman`,
or `apk` on Linux. Provider CLIs are not installed for you; install and sign
in to them through each provider's official route, or use the API fallback.

Useful bootstrap options:

```bash
./bootstrap.sh --help
./bootstrap.sh --no-attach                  # create session, do not attach
./bootstrap.sh --resume                     # show status and attach to existing session
./bootstrap.sh --with-infra-engineer        # add optional infra-engineer worker
./bootstrap.sh --session my-team            # custom tmux session name
./bootstrap.sh --dir /path/to/your/project  # working directory for every role
```

## Live Grok setup

Grok is the default provider, so a plain bootstrap run selects Grok for
every role.

Interactive CLI route, preferred for tool use and file editing:

```bash
# Install and sign in to the official Grok Build CLI first, then:
./bootstrap.sh --dry-run
./bootstrap.sh
```

API fallback route, chat-only:

```bash
export XAI_API_KEY="your-key-here"
# Optional; defaults to grok-4.7
export GROK_MODEL="grok-4.7"
./bootstrap.sh --dry-run --provider grok
./bootstrap.sh --provider grok
```

Never commit API keys. Export them in your shell, load them from an approved
secret manager, or keep them in a local `.env` file. `.env` and `.env.*` are
gitignored except `.env.example`; verify that before relying on it with
`git check-ignore .env`.

## Anthropic and OpenAI setup

Anthropic for every role, using the Claude Code CLI if installed, otherwise
the Messages API fallback:

```bash
./bootstrap.sh --provider anthropic

# API fallback instead of CLI:
export ANTHROPIC_API_KEY="your-key-here"
export ANTHROPIC_MODEL="your-model-name"
./bootstrap.sh --provider anthropic
```

OpenAI for every role, using the Codex CLI if installed, otherwise the
Responses API fallback:

```bash
./bootstrap.sh --provider openai

# API fallback instead of CLI:
export OPENAI_API_KEY="your-key-here"
export OPENAI_MODEL="your-model-name"
./bootstrap.sh --provider openai
```

Anthropic and OpenAI API fallbacks require an explicit model environment
variable so no stale model name is baked into the repo.

## Mixed providers per role

```bash
./bootstrap.sh \
  --provider grok \
  --provider-for frontend-engineer=anthropic \
  --provider-for backend-engineer=openai \
  --provider-for ai-engineer=grok \
  --provider-for qa=grok
```

Bootstrap checks only the selected providers. For a no-key rehearsal of the
same selection, force mock execution while keeping the provider
configuration:

```bash
TMUX_AGENTIC_ORCH_MOCK=1 ./bootstrap.sh --no-attach \
  --provider grok \
  --provider-for frontend-engineer=anthropic \
  --provider-for backend-engineer=openai \
  --provider-for qa=grok
./utils/status.sh
```

Provider resolution order per role:

1. `--provider-for ROLE=PROVIDER` or `TMUX_AGENTIC_ORCH_PROVIDER_<ROLE>`
2. `--provider PROVIDER` or `TMUX_AGENTIC_ORCH_PROVIDER`
3. Persisted selection from the last bootstrap
   (`.tmux-agentic-orchestrator/providers.conf`, read by
   status/restart/ensure)
4. Default: `grok`

`--mock` is shorthand for `--provider mock`.

## Environment variables

[`.env.example`](.env.example) lists supported variable names with empty
placeholders only. It is documentation, not a file the scripts load
automatically. Put real values in your shell, a local `.env` file or an
approved secret manager. `.env` and `.env.*` are gitignored except
`.env.example`; verify with `git check-ignore .env` before relying on that
protection. Never commit real keys, and never paste credentials, tokens,
private keys, or personal or client-confidential data into artefacts,
prompts, dispatches, utilities or docs.

| Variable | Purpose |
|---|---|
| `TMUX_AGENTIC_ORCH_PROVIDER` | Global provider: `grok`, `anthropic`, `openai`, `mock` |
| `TMUX_AGENTIC_ORCH_PROVIDER_<ROLE>` | Per-role provider, e.g. `TMUX_AGENTIC_ORCH_PROVIDER_QA=openai` |
| `TMUX_AGENTIC_ORCH_SESSION` | tmux session name; default `tmux-agentic-orchestrator` |
| `TMUX_AGENTIC_ORCH_DIR` | Working directory for every role |
| `TMUX_AGENTIC_ORCH_STATE_DIR` | Runtime state directory; default `.tmux-agentic-orchestrator/` |
| `TMUX_AGENTIC_ORCH_MOCK=1` | Force mock execution for selected providers |
| `TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1` | Enable the optional infra-engineer worker |
| `TMUX_AGENTIC_ORCH_PROVIDER_INFRA_ENGINEER` | Provider for infra-engineer; setting it also enables the role |
| `XAI_API_KEY` | Grok API fallback key |
| `GROK_MODEL` | Grok API model; optional, default `grok-4.7` |
| `ANTHROPIC_API_KEY` | Anthropic API fallback key |
| `ANTHROPIC_MODEL` | Anthropic API model; required for API fallback |
| `OPENAI_API_KEY` | OpenAI API fallback key |
| `OPENAI_MODEL` | OpenAI API model; required for API fallback |

Example shell setup for a mixed team:

```bash
export TMUX_AGENTIC_ORCH_PROVIDER=grok
export TMUX_AGENTIC_ORCH_PROVIDER_FRONTEND_ENGINEER=anthropic
export TMUX_AGENTIC_ORCH_PROVIDER_BACKEND_ENGINEER=openai
export XAI_API_KEY="your-key-here"
export ANTHROPIC_API_KEY="your-key-here"
export ANTHROPIC_MODEL="your-model-name"
export OPENAI_API_KEY="your-key-here"
export OPENAI_MODEL="your-model-name"
./bootstrap.sh --dry-run
```

## Day-to-day use

```bash
# Status: session, windows, provider per role, heartbeat state
./utils/status.sh

# Send work to a worker
./utils/send-task.sh frontend-engineer "Audit the landing page accessibility and save evidence."
./utils/send-task.sh qa "Verify the demo flow and report exact results."

# Attach, detach, stop
tmux attach -t tmux-agentic-orchestrator
# detach: Ctrl-b then d
tmux kill-session -t tmux-agentic-orchestrator

# Recover missing windows or restart one stale worker
./ensure-workers.sh
./restart-worker.sh ai-engineer
```

Tasks are written to `.tmux-agentic-orchestrator/dispatches/`, including the
worker's provider, and only a one-line file pointer is pasted into the
worker pane. Runtime state, artifacts, logs and heartbeats live under
`.tmux-agentic-orchestrator/` and are gitignored.

Before repeating a manual sequence, check `utils/` for an existing utility.
When a task is likely to recur, create or update a small tested utility in
`utils/`, document its usage, and have workers use it rather than repeating
ad hoc commands. Keep secrets, client-specific values and one-off state out
of utilities; pass those as arguments or environment variables.

If you used a custom session or state directory, pass the same environment
to the utility scripts:

```bash
TMUX_AGENTIC_ORCH_SESSION=my-team ./utils/status.sh
TMUX_AGENTIC_ORCH_SESSION=my-team ./ensure-workers.sh
```

## Worker prompts

The generic role prompts are included so the orchestrator is useful out of
the box:

- [`prompts/orchestrator.md`](prompts/orchestrator.md)
- [`prompts/frontend-engineer.md`](prompts/frontend-engineer.md)
- [`prompts/backend-engineer.md`](prompts/backend-engineer.md)
- [`prompts/ai-engineer.md`](prompts/ai-engineer.md)
- [`prompts/infra-engineer.md`](prompts/infra-engineer.md) (optional worker)
- [`prompts/qa.md`](prompts/qa.md)

Adapt them to your codebase, standards and approval rules before live use:
add your stack, test commands, review gates, evidence requirements and any
actions that need human approval. Keep secrets and private client material
out of prompts. Restart a worker after changing its prompt so the new
instructions are loaded:

```bash
./restart-worker.sh frontend-engineer
```

## Provider adapters

Each adapter implements the same contract:
`providers/<name>.sh {capabilities|check|launch ROLE}`.

Inspect capabilities or check a provider route with:

```bash
./providers/grok.sh capabilities
./providers/anthropic.sh check
./providers/openai.sh capabilities
./providers/mock.sh check
```

Capability contract per adapter: interactive CLI, API fallback, tool use,
file editing, streaming, auth method, required/optional environment
variables, check command and install hint.

## Artefacts and runtime state

Use [`artefacts/`](artefacts/README.md) for deliberate, reusable,
non-sensitive data, example outputs, screenshots, recordings and evaluation
evidence. Runtime deliverables, logs and heartbeats remain under
`.tmux-agentic-orchestrator/artifacts/` and `.tmux-agentic-orchestrator/`
state.

Contents of `artefacts/` are gitignored by default, except
`artefacts/README.md`, so local data does not accidentally publish. Only
deliberately reviewed non-sensitive files should be force-added or
published. Never put credentials, tokens, private keys, personal data or
client-confidential material in `artefacts/`; secure values belong only in a
local `.env` file or an approved secret manager.

## Troubleshooting

**`tmux` or Python 3 missing.** Run `./bootstrap.sh --dry-run` to see the
plan, then either install them yourself or rerun with `--yes` to allow
bootstrap to use a supported package manager. Use `--no-install` when you
want a clear failure instead of installation.

**Provider CLI missing.** Bootstrap checks only selected providers and
reports the missing route. Install and sign in to the provider's official
CLI, set its API key/model environment variables for the chat-only fallback,
choose another provider, or rehearse with `--mock`.

**API key or model missing.** Grok API fallback needs `XAI_API_KEY`.
Anthropic needs `ANTHROPIC_API_KEY` and `ANTHROPIC_MODEL`. OpenAI needs
`OPENAI_API_KEY` and `OPENAI_MODEL`. Check the variables are exported in
the same shell that runs bootstrap; `.env.example` is not loaded
automatically.

**Permission denied running scripts.** Restore executable bits with the
`chmod +x` command in the clone section, or invoke scripts through Bash,
for example `bash bootstrap.sh --mock`.

**Session already exists.** Attach with
`tmux attach -t tmux-agentic-orchestrator`, resume with
`./bootstrap.sh --resume`, use a different `--session NAME`, or stop the old
session with `tmux kill-session -t tmux-agentic-orchestrator`.

**Stale or missing worker.** Run `./utils/status.sh`, then
`./ensure-workers.sh` to recreate missing windows or
`./restart-worker.sh ROLE` to restart one role with the persisted provider
selection.

**API worker cannot edit files or run commands.** That is by design. Use
the provider's interactive CLI route for tool use and file editing.

## Tests

```bash
./tests/run-tests.sh
```

Tests cover shell syntax, adapter capability contracts, bootstrap dry-run
for each provider, per-role mixed providers, missing-provider failure,
mock tmux topology for each provider selection, the default five-pane and
optional infra-engineer six-pane topologies, dispatch/status/restart/
ensure, and a secret-pattern scan.

## Architecture

See [`docs/architecture.md`](docs/architecture.md) for the provider-neutral
core, adapter contract, state layout and dispatch flow.

## Licence

Copyright 2026 Markera OÜ.

Licensed under the Apache License, Version 2.0. See [`LICENSE`](LICENSE).
