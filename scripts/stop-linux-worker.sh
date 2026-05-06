#!/usr/bin/env sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STATE_DIR="$ROOT_DIR/.symphony-docker/linux-worker"
WORKER_DIR="$ROOT_DIR/docker/linux-worker"
COMPOSE_ENV_PATH="$STATE_DIR/compose.env"
TOKEN_FILE_PATH="$STATE_DIR/github_token"
TEMP_ENV_PATH="$STATE_DIR/compose.stop.env"

if [ ! -f "$COMPOSE_ENV_PATH" ]; then
  echo "Compose env file not found: $COMPOSE_ENV_PATH" >&2
  exit 1
fi

if [ ! -f "$TOKEN_FILE_PATH" ]; then
  : >"$TOKEN_FILE_PATH"
fi

cp "$COMPOSE_ENV_PATH" "$TEMP_ENV_PATH"

if ! grep -q '^SYMPHONY_DOCKER_GITHUB_TOKEN_FILE=' "$TEMP_ENV_PATH"; then
  printf 'SYMPHONY_DOCKER_GITHUB_TOKEN_FILE=%s\n' "$(cygpath -m "$TOKEN_FILE_PATH")" >>"$TEMP_ENV_PATH"
fi

docker compose --env-file "$TEMP_ENV_PATH" -f "$WORKER_DIR/docker-compose.yml" down

rm -f "$TEMP_ENV_PATH"
