#!/usr/bin/env sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STATE_DIR="$ROOT_DIR/.symphony-docker/linux-worker"
SSH_CONFIG_PATH="$STATE_DIR/ssh_config"
WORKFLOW_PATH="$ROOT_DIR/elixir/WORKFLOW.docker-worker.md"
ENV_FILE="${SYMPHONY_ENV_FILE:-$ROOT_DIR/.env}"

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$ENV_FILE"
  set +a
fi

if [ ! -f "$SSH_CONFIG_PATH" ]; then
  echo "SSH config not found: $SSH_CONFIG_PATH" >&2
  echo "Run ./scripts/start-linux-worker.sh first." >&2
  exit 1
fi

if [ -z "${SOURCE_REPO_URL:-}" ]; then
  echo "SOURCE_REPO_URL is not set. Put it in $ENV_FILE or export it before running Symphony." >&2
  exit 1
fi

export SYMPHONY_SSH_CONFIG=$(cygpath -m "$SSH_CONFIG_PATH")

exec "$ROOT_DIR/scripts/run-local-symphony.sh" "$WORKFLOW_PATH"
