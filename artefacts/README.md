# Artefacts

Use this directory for deliberate, reusable, non-sensitive data and evidence:
example outputs, screenshots, recordings, evaluation evidence and similar
material that is useful beyond one runtime session.

Runtime output is different. Worker deliverables, logs and heartbeats belong
under `.tmux-agentic-orchestrator/artifacts/` and `.tmux-agentic-orchestrator/`
state, which are local and gitignored.

Contents of `artefacts/` are gitignored by default, except this README, so
local data does not accidentally publish. Only deliberately reviewed,
non-sensitive files should be force-added or published, for example with
`git add -f artefacts/<reviewed-file>`.

Never put credentials, tokens, private keys, personal data or
client-confidential material in `artefacts/`. Secure values belong only in a
local `.env` file or an approved secret manager. `.env` and `.env.*` are
gitignored except `.env.example`, which may contain names and empty
placeholders only. Verify the protection before relying on it:

```bash
git check-ignore .env
```
