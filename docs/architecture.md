# Architecture

## Topology

Default 1+4 topology. An optional fifth worker, `infra-engineer`, is
created only when enabled at bootstrap (`--with-infra-engineer`,
`TMUX_AGENTIC_ORCH_WITH_INFRA_ENGINEER=1`, or a provider override for the
role). A fresh bootstrap without the flag returns to the default topology.

```text
tmux session: tmux-agentic-orchestrator
├── orchestrator
├── frontend-engineer
├── backend-engineer
├── ai-engineer
├── infra-engineer   # optional, production deployments
└── qa
```

Backend engineer owns APIs, data and application reliability.
Infra-engineer owns the production environment: deployment, cloud/IAM,
networking, observability, backups, incident runbooks and cost controls,
with explicit human approval required for production changes.

Each role runs in its own tmux window and receives its generic prompt from
`prompts/<role>.md` via a tmux paste buffer.

## Provider-neutral core

The core knows roles, panes, dispatch and state. It does not know provider
CLIs, API shapes or credentials.

- `bootstrap.sh` — provider selection, dependency check for selected
  providers only, session/window creation, role-prompt delivery,
  resume/dry-run/mock modes.
- `lib/common.sh` — role/provider registries, optional infra-engineer
  topology resolution, provider resolution,
  persisted selection, pane resolution, state directories, heartbeats,
  launch command construction.
- `utils/send-task.sh` — file-pointer task dispatch with chunked tmux paste.
- `utils/status.sh` — status/heartbeat sweep with provider per role.
- Repeatable manual sequences belong in small tested utilities under
  `utils/`, with documented usage, rather than repeated ad hoc commands.
  Secrets, client-specific values and one-off state stay out of utilities
  and are passed as arguments or environment variables.
- `ensure-workers.sh` — idempotent missing-window recovery, pane-scoped only.
- `restart-worker.sh` — pane-scoped restart for one exact role, using the
  persisted provider selection.
- `prompts/` — generic role prompts, provider-independent.

## Provider adapters

One repo, provider adapters. Separate provider forks would duplicate the
core and drift; adapters keep bootstrap/dispatch/status/QA fixes in one
place. Grok is the default provider.

```text
providers/
├── grok.sh       # default: Grok Build CLI, else Grok API fallback
├── anthropic.sh  # Claude Code CLI, else Anthropic Messages API fallback
├── openai.sh     # Codex CLI, else OpenAI Responses API fallback
└── mock.sh       # deterministic local worker
lib/adapter.sh    # shared contract implementation
worker.py         # mock + chat-only streaming API fallback worker
```

Adapter contract: `providers/<name>.sh {capabilities|check|launch ROLE}`.

Capability fields: provider, label, interactive CLI, API fallback, tool
use, file editing, streaming, auth method, required/optional environment
variables, check command, install hint.

Route preference inside every adapter:

1. Mock execution when the provider is `mock` or `TMUX_AGENTIC_ORCH_MOCK=1`.
2. Official interactive CLI when installed (`grok`, `claude`, `codex`) for
   tool-using, file-editing work in the tmux pane.
3. Chat-only streaming API fallback in `worker.py`, key and model from the
   environment. Anthropic/OpenAI require an explicit model variable; Grok
   defaults to `grok-4.7` via `GROK_MODEL`.

The API fallback must not silently gain shell/file execution. Tool hooks
are a future extension point requiring explicit allowlists, human approval,
audit logs and tests.

## Provider selection

Resolution order per role: per-role flag/env, global flag/env, persisted
bootstrap selection (`.tmux-agentic-orchestrator/providers.conf`), then `grok`.

Bootstrap writes the persisted selection so `utils/status.sh`,
`send-task.sh`, `restart-worker.sh` and `ensure-workers.sh` in a fresh
shell resolve the same providers and topology: `providers.conf` contains
an `infra-engineer` line only when that window was created. The file is
parsed with a strict whitelist and never sourced.

Mixed example: orchestrator and QA on Grok, frontend on Anthropic, backend
on OpenAI, AI engineer on Grok.

## State and output

Runtime state is local and gitignored:

```text
.tmux-agentic-orchestrator/
├── providers.conf  # persisted provider per role
├── dispatches/     # task files sent to workers
├── artifacts/      # worker deliverables
├── logs/           # local logs
└── status/         # heartbeat JSON per role, including provider
```

Dispatch files are the source of truth for task bodies and record the
worker's provider. Tmux paste carries only a pointer, avoiding truncation
and terminal flooding.

`artefacts/` is for deliberate, reusable, non-sensitive data, example
outputs, screenshots, recordings and evaluation evidence. Runtime
deliverables, logs and heartbeats remain in the state directory above.
`artefacts/` contents are gitignored by default except
`artefacts/README.md`; only deliberately reviewed non-sensitive files
should be force-added or published.

## Safety boundaries

- Bootstrap checks only selected providers and lists missing components.
- Installation of `tmux`/Python 3 is prompted by default; `--yes` is
  explicit non-interactive consent; `--no-install` fails clearly;
  `--dry-run` changes nothing; versions are verified after install.
- Bootstrap never silently installs system packages and never runs remote
  provider installers automatically. Provider CLIs are installed manually
  from official docs, or the API fallback is used.
- Secure values come only from a local `.env` file or an approved secret
  manager and are never printed. `.env` and `.env.*` are gitignored except
  `.env.example`, which contains names and empty placeholders only; verify
  with `git check-ignore .env` before relying on that protection.
- Credentials, tokens, private keys, and personal or client-confidential
  data never belong in artefacts, prompts, dispatches, utilities or docs.
- Restart/ensure operations resolve exact session/window/pane targets and
  abort rather than targeting the current pane.

## Supported platforms

- macOS with Homebrew for dependency installation.
- Linux with `apt-get`, `dnf`, `pacman`, or `apk` for dependency installation.
- Other platforms can run the scripts if `tmux`, Python 3 and the selected
  provider routes are already available; bootstrap fails clearly when it
  cannot install a missing component.
