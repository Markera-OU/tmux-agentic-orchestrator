#!/usr/bin/env bash
# Mock provider adapter: deterministic local worker, no network or key.
set -euo pipefail
PROVIDER_NAME="mock"
PROVIDER_LABEL="Mock (local deterministic)"
PROVIDER_CLI=""
PROVIDER_CLI_LABEL=""
PROVIDER_API_KEY_ENV=""
PROVIDER_MODEL_ENV=""
PROVIDER_MODEL_REQUIRED=0
PROVIDER_TOOL_USE="none"
PROVIDER_FILE_EDITING="none"
PROVIDER_AUTH="none"
PROVIDER_INSTALL_HINT="none; bundled worker.py"
PROVIDER_CHECK_COMMAND="./providers/mock.sh check"
# shellcheck source=../lib/adapter.sh
source "$(cd "$(dirname "$0")/.." && pwd)/lib/adapter.sh"
adapter_main "$@"
