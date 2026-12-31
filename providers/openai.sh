#!/usr/bin/env bash
# OpenAI provider adapter.
set -euo pipefail
PROVIDER_NAME="openai"
PROVIDER_LABEL="OpenAI"
PROVIDER_CLI="codex"
PROVIDER_CLI_LABEL="Codex CLI"
PROVIDER_API_KEY_ENV="OPENAI_API_KEY"
PROVIDER_MODEL_ENV="OPENAI_MODEL"
PROVIDER_MODEL_REQUIRED=1
PROVIDER_AUTH="Codex login, or OPENAI_API_KEY environment variable"
PROVIDER_INSTALL_HINT="install Codex CLI from official OpenAI docs; bootstrap never runs remote installers automatically"
PROVIDER_CHECK_COMMAND="codex --version"
# shellcheck source=../lib/adapter.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib/adapter.sh"
adapter_main "$@"
