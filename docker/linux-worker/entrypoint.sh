#!/bin/sh
set -eu

install -d -m 700 /root/.ssh /root/.codex /workspaces
mkdir -p /root/.config/gh

if [ ! -s /run/symphony/ssh/authorized_key.pub ]; then
  echo "missing authorized key at /run/symphony/ssh/authorized_key.pub" >&2
  exit 1
fi

install -m 600 /run/symphony/ssh/authorized_key.pub /root/.ssh/authorized_keys

if [ -f /run/symphony/gitconfig ]; then
  cp /run/symphony/gitconfig /root/.gitconfig
fi

if [ -n "${SOURCE_REPO_URL:-}" ]; then
  cat > /etc/profile.d/symphony-worker-env.sh <<EOF
export SOURCE_REPO_URL='${SOURCE_REPO_URL}'
EOF
  chmod 644 /etc/profile.d/symphony-worker-env.sh
fi

git config --global safe.directory '*'

if [ -s /run/symphony/gh_hosts.yml ]; then
  cp /run/symphony/gh_hosts.yml /root/.config/gh/hosts.yml
fi

if [ -s /run/symphony/github_token ]; then
  rm -f /root/.config/gh/hosts.yml
  gh auth login --hostname github.com --with-token < /run/symphony/github_token >/dev/null 2>&1 || true
fi

if [ -f /root/.config/gh/hosts.yml ]; then
  gh auth setup-git >/dev/null 2>&1 || true
fi

exec /usr/sbin/sshd -D -e
