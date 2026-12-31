#!/usr/bin/env bash
# Anthropic provider adapter.
set -euo pipefail
PROVIDER_NAME="anthropic"
PROVIDER_LABEL="Anthropic Claude"
PROVIDER_CLI="claude"
PROVIDER_CLI_LABEL="Claude Code CLI"
PROVIDER_API_KEY_ENV="ANTHROPIC_API_KEY"
PROVIDER_MODEL_ENV="ANTHROPIC_MODEL"
PROVIDER_MODEL_REQUIRED=1
PROVIDER_AUTH="Claude Code login, or ANTHROPIC_API_KEY environment variable"
PROVIDER_INSTALL_HINT="install Claude Code from official Anthropic docs; bootstrap never runs remote installers automatically"
PROVIDER_CHECK_COMMAND="claude --version"
# shellcheck source=../lib/adapter.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib/adapter.sh"
adapter_main "$@"
