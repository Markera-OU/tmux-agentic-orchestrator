#!/usr/bin/env bash
# Grok provider adapter (default/headline provider).
set -euo pipefail
PROVIDER_NAME="grok"
PROVIDER_LABEL="Grok (xAI/SpaceXSI)"
PROVIDER_CLI="grok"
PROVIDER_CLI_LABEL="Grok Build CLI"
PROVIDER_API_KEY_ENV="XAI_API_KEY"
PROVIDER_MODEL_ENV="GROK_MODEL"
PROVIDER_MODEL_REQUIRED=0
PROVIDER_AUTH="Grok Build browser/device login, or XAI_API_KEY environment variable"
PROVIDER_INSTALL_HINT="install Grok Build from official xAI/SpaceXSI docs; bootstrap never runs remote installers automatically"
PROVIDER_CHECK_COMMAND="grok --version"
# shellcheck source=../lib/adapter.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib/adapter.sh"
adapter_main "$@"
