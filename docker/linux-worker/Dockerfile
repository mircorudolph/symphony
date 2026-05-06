FROM node:20-bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
    gh \
    openssh-server \
    python3 \
    python3-pip \
    python3-venv \
    ripgrep \
  && rm -rf /var/lib/apt/lists/*

RUN curl -LsSf https://astral.sh/uv/install.sh | sh \
  && ln -sf /root/.local/bin/uv /usr/local/bin/uv

RUN install -d -m 700 \
    /root/.ssh \
    /root/.codex \
    /root/.config/gh \
    /run/symphony/ssh \
    /var/run/sshd \
    /workspaces

RUN npm install --global @openai/codex

COPY symphony-linux-worker.conf /etc/ssh/sshd_config.d/symphony-linux-worker.conf
COPY entrypoint.sh /usr/local/bin/symphony-linux-worker
RUN chmod 755 /usr/local/bin/symphony-linux-worker

EXPOSE 22

ENTRYPOINT ["/usr/local/bin/symphony-linux-worker"]
