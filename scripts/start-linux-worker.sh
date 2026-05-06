#!/usr/bin/env sh
set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
STATE_DIR="$ROOT_DIR/.symphony-docker/linux-worker"
WORKER_DIR="$ROOT_DIR/docker/linux-worker"
ENV_FILE="${SYMPHONY_ENV_FILE:-$ROOT_DIR/.env}"
KEY_PATH="$STATE_DIR/worker_key"
PUB_KEY_PATH="$KEY_PATH.pub"
GH_STATE_DIR="$STATE_DIR/gh-config"
GH_HOSTS_COPY="$STATE_DIR/gh-hosts.yml"
GITCONFIG_PATH="$STATE_DIR/gitconfig"
GITHUB_TOKEN_PATH="$STATE_DIR/github_token"
COMPOSE_ENV_PATH="$STATE_DIR/compose.env"
SSH_CONFIG_PATH="$STATE_DIR/ssh_config"
WORKER_PORT="${SYMPHONY_DOCKER_WORKER_PORT:-2222}"

normalize_host_path() {
  case "$1" in
    [A-Za-z]:/*|[A-Za-z]:\\*)
      cygpath "$1"
      ;;
    *)
      printf '%s\n' "$1"
      ;;
  esac
}

if [ -n "${CODEX_AUTH_JSON:-}" ]; then
  AUTH_JSON=$(normalize_host_path "$CODEX_AUTH_JSON")
else
  AUTH_JSON="$HOME/.codex/auth.json"
fi

if [ -n "${GH_HOSTS_YML:-}" ]; then
  HOSTS_YML=$(normalize_host_path "$GH_HOSTS_YML")
elif [ -n "${APPDATA:-}" ]; then
  HOSTS_YML="$(cygpath "$APPDATA")/GitHub CLI/hosts.yml"
else
  HOSTS_YML=""
fi

mkdir -p "$STATE_DIR" "$GH_STATE_DIR"

if [ -f "$ENV_FILE" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$ENV_FILE"
  set +a
fi

if [ -z "${SOURCE_REPO_URL:-}" ]; then
  echo "SOURCE_REPO_URL is not set. Put it in $ENV_FILE or export it before starting the worker." >&2
  exit 1
fi

if [ ! -f "$AUTH_JSON" ]; then
  echo "Codex auth file not found: $AUTH_JSON" >&2
  echo "Sign in with Codex first, or set CODEX_AUTH_JSON to the correct auth.json path." >&2
  exit 1
fi

if [ ! -f "$KEY_PATH" ]; then
  ssh-keygen -t ed25519 -N "" -f "$KEY_PATH" >/dev/null
fi

if [ -f "$HOSTS_YML" ]; then
  cp "$HOSTS_YML" "$GH_STATE_DIR/hosts.yml"
  cp "$HOSTS_YML" "$GH_HOSTS_COPY"
else
  : >"$GH_HOSTS_COPY"
fi

GIT_USER_NAME=$(git config --global user.name || true)
GIT_USER_EMAIL=$(git config --global user.email || true)

if [ -z "$GIT_USER_NAME" ] || [ -z "$GIT_USER_EMAIL" ]; then
  echo "Git identity not found. Set git global user.name and user.email first." >&2
  exit 1
fi

cat >"$GITCONFIG_PATH" <<EOF
[user]
	name = $GIT_USER_NAME
	email = $GIT_USER_EMAIL
EOF

if [ -n "${GITHUB_TOKEN:-}" ]; then
  printf '%s' "$GITHUB_TOKEN" >"$GITHUB_TOKEN_PATH"
else
  : >"$GITHUB_TOKEN_PATH"
fi

AUTHORIZED_KEY_WIN=$(cygpath -m "$PUB_KEY_PATH")
AUTH_JSON_WIN=$(cygpath -m "$AUTH_JSON")
GH_CONFIG_DIR_WIN=$(cygpath -m "$GH_STATE_DIR")
GH_HOSTS_FILE_WIN=$(cygpath -m "$GH_HOSTS_COPY")
GITCONFIG_WIN=$(cygpath -m "$GITCONFIG_PATH")
GITHUB_TOKEN_WIN=$(cygpath -m "$GITHUB_TOKEN_PATH")
SSH_CONFIG_MIXED=$(cygpath -m "$SSH_CONFIG_PATH")
KEY_MIXED=$(cygpath -m "$KEY_PATH")

cat >"$COMPOSE_ENV_PATH" <<EOF
SYMPHONY_DOCKER_WORKER_PORT=$WORKER_PORT
SYMPHONY_DOCKER_AUTHORIZED_KEY=$AUTHORIZED_KEY_WIN
SYMPHONY_DOCKER_AUTH_JSON=$AUTH_JSON_WIN
SYMPHONY_DOCKER_GH_HOSTS_FILE=$GH_HOSTS_FILE_WIN
SYMPHONY_DOCKER_GITCONFIG=$GITCONFIG_WIN
SYMPHONY_DOCKER_GITHUB_TOKEN_FILE=$GITHUB_TOKEN_WIN
SOURCE_REPO_URL=$SOURCE_REPO_URL
EOF

cat >"$SSH_CONFIG_PATH" <<EOF
Host symphony-linux-worker
  HostName 127.0.0.1
  User root
  Port $WORKER_PORT
  IdentityFile $KEY_MIXED
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  IdentitiesOnly yes
EOF

docker compose --env-file "$COMPOSE_ENV_PATH" -f "$WORKER_DIR/docker-compose.yml" up --build -d

i=0
until ssh -F "$SSH_CONFIG_PATH" symphony-linux-worker true >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge 30 ]; then
    echo "Linux worker did not become reachable over SSH in time." >&2
    exit 1
  fi
  sleep 1
done

if ! docker exec symphony-linux-worker gh auth status >/dev/null 2>&1; then
  echo "GitHub auth inside the worker is invalid." >&2
  echo "Set GITHUB_TOKEN in $ENV_FILE to a valid GitHub token, or refresh the auth source used for the worker." >&2
  exit 1
fi

echo "Linux worker is starting."
echo "SSH config: $SSH_CONFIG_MIXED"
