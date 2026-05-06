#!/usr/bin/env sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ELIXIR_DIR="$ROOT_DIR/elixir"
GIT_BASH_BIN="/c/Program Files/Git/bin"
GIT_BASH_USR_BIN="/c/Program Files/Git/usr/bin"
NPM_BIN="/c/Users/mirco/AppData/Roaming/npm"

WORKFLOW_PATH=${1:-"$ELIXIR_DIR/WORKFLOW.local.md"}
ENV_FILE=${SYMPHONY_ENV_FILE:-"$ROOT_DIR/.env"}

if [ ! -f "$WORKFLOW_PATH" ]; then
  echo "Workflow file not found: $WORKFLOW_PATH" >&2
  exit 1
fi

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$ENV_FILE"
  set +a
fi

# Ensure Symphony finds Git Bash instead of the WSL bash launcher, and expose npm globals to bash-launched workers.
export PATH="$GIT_BASH_BIN:$GIT_BASH_USR_BIN:$NPM_BIN:$PATH"

PORT=${SYMPHONY_PORT:-4000}

if command -v mise >/dev/null 2>&1; then
  MISE_BIN=$(command -v mise)
elif [ -x "/c/Users/mirco/AppData/Local/Microsoft/WinGet/Packages/jdx.mise_Microsoft.Winget.Source_8wekyb3d8bbwe/mise/bin/mise.exe" ]; then
  MISE_BIN="/c/Users/mirco/AppData/Local/Microsoft/WinGet/Packages/jdx.mise_Microsoft.Winget.Source_8wekyb3d8bbwe/mise/bin/mise.exe"
else
  echo "mise was not found on PATH and no fallback install path was found." >&2
  echo "Open a new shell after installing mise, or update MISE_BIN in this script." >&2
  exit 1
fi

cd "$ELIXIR_DIR"

exec "$MISE_BIN" exec -- escript ./bin/symphony \
  --i-understand-that-this-will-be-running-without-the-usual-guardrails \
  --port "$PORT" \
  "$WORKFLOW_PATH"
