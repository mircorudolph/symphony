# Symphony on Windows with a Linux Docker Worker

This guide is for teammates running Symphony from a Windows laptop.

It documents:

- the local setup that finally worked
- the pitfalls we hit on the way there
- the fixes that made the setup reliable
- a production-ready architecture for running Symphony for a whole team

The recommended local setup is:

- Symphony orchestrator on Windows
- Codex worker inside a Linux Docker container over SSH
- Linear as the tracker
- GitHub as the source of truth for branches and PRs

We do **not** recommend the all-Windows worker path for unattended Git workflows. It repeatedly failed on shell resolution, Codex runtime mismatches, and `.git` permissions.

## Working architecture

Roles:

- `Symphony`: the orchestrator, running on your Windows host
- `Codex`: the coding agent started by Symphony
- `Linux Docker worker`: the execution host where the repo is cloned and work happens

Important consequence:

- issue workspaces live inside the Linux worker at `/workspaces/<ISSUE-ID>`
- they are not normal Windows folders you edit directly in Cursor
- you normally inspect work through the PR, or `docker exec` into the worker when needed

## Why we moved to a Linux worker

The original Windows-local worker path was unstable for unattended automation.

Main failures we hit:

- Windows resolved `bash` to `C:\Windows\System32\bash.exe` instead of Git Bash
- older standalone Codex binaries were incompatible with the current config format
- PowerShell shim resolution was inconsistent
- Codex's Windows sandbox user could edit files but often could not write `.git` metadata
- Git operations failed with:
  - `.git\index.lock: Permission denied`
  - `.git\FETCH_HEAD: Permission denied`
  - `insufficient permission for adding an object to repository database .git/objects`

We tried ACL repair hooks on Windows. They were only partial workarounds. The root cause was the mismatch between your Windows user and the Codex sandbox identity.

## Files added or changed in this repo

Top level:

- `.gitignore`
- `.env.example`

Docs:

- `docs/instructions.md`
- `docs/architecture.md`

Scripts:

- `scripts/run-local-symphony.sh`
- `scripts/run-symphony-linux-worker.sh`
- `scripts/start-linux-worker.sh`
- `scripts/stop-linux-worker.sh`

Docker worker bundle:

- `docker/linux-worker/Dockerfile`
- `docker/linux-worker/docker-compose.yml`
- `docker/linux-worker/entrypoint.sh`
- `docker/linux-worker/symphony-linux-worker.conf`

Workflows:

- `elixir/WORKFLOW.md`
  - upstream sample from the repo, kept unchanged as reference
- `elixir/WORKFLOW.local.md`
  - older Windows-local worker path, kept only as a fallback/debug reference
- `elixir/WORKFLOW.docker-worker.md`
  - recommended Windows host + Linux Docker worker path

## What you need installed on Windows

- Git for Windows
- Docker Desktop
- Node.js and npm
- `mise`
- OpenAI Codex CLI
- GitHub CLI

## 1. Clone Symphony into the target folder

Use an empty folder and clone into `.` so you do not create `symphony/symphony`.

```powershell
git clone https://github.com/openai/symphony .
```

## 2. Install `mise`

Symphony's Elixir app expects pinned Erlang and Elixir versions from `elixir/mise.toml`.

```powershell
winget install --id jdx.mise -e --accept-package-agreements --accept-source-agreements
```

## 3. Install the Elixir runtime and build Symphony

From the repo root:

```powershell
cd elixir
mise trust
mise install
mise exec -- mix setup
mise exec -- mix build
cd ..
```

Important Windows note:

- the reliable invocation is `mise exec -- escript ./bin/symphony ...`
- direct `./bin/symphony` execution was not reliable in PowerShell

## 4. Install the official standalone Codex CLI

Use the official npm package, not an old sandbox binary.

```powershell
npm.cmd install -g @openai/codex
```

Verify:

```powershell
codex.cmd --version
codex.cmd app-server --help
```

On our machine the working install path was:

```text
C:\Users\mirco\AppData\Roaming\npm\codex.cmd
```

Important notes:

- PowerShell may prefer `codex.ps1`
- for Windows automation we relied on the `codex.cmd` install
- the Linux worker itself uses `codex` directly inside Linux

## 5. Sign in to Codex on the host

You need a host-side Codex auth file because the Linux worker mounts it read-only into `/root/.codex/auth.json`.

If needed:

```powershell
codex login
```

Expected host auth file:

```text
C:\Users\<you>\.codex\auth.json
```

## 6. Install and authenticate GitHub CLI on the host

Install if needed:

```powershell
winget install --id GitHub.cli -e
```

Authenticate:

```powershell
gh auth login
gh auth status
```

Why this still matters:

- we use host Git identity and auth state as input for worker setup
- host `gh` is also the easiest way to get a GitHub token if you want to reuse your current login:

```powershell
gh auth token
```

## 7. Make sure your host Git identity is configured

The worker needs a Git author identity for commits.

Verify:

```powershell
git config --global user.name
git config --global user.email
```

If missing:

```powershell
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

## 8. Create the root `.env`

Create a repo-root `.env` file:

```sh
LINEAR_API_KEY=your_linear_api_key
LINEAR_ASSIGNEE=me
SOURCE_REPO_URL=https://github.com/<org>/<repo>
GITHUB_TOKEN=your_github_token
SYMPHONY_PORT=4000
```

Notes:

- `LINEAR_ASSIGNEE=me` means Symphony only picks up issues assigned to the API key owner
- `SOURCE_REPO_URL` is the repo that each issue workspace clones
- `GITHUB_TOKEN` is the recommended way to give the Linux worker valid GitHub auth for clone, push, and PR automation

For the Docker-worker workflow, `SYMPHONY_WORKSPACE_ROOT` is not used. The worker uses `/workspaces` inside the Linux container.

Important:

- `SOURCE_REPO_URL` must be present before starting the worker
- the worker's `after_create` and `before_run` hooks use it inside Linux
- if it is missing, the issue workspace may be created without a repository checkout
- if you change `SOURCE_REPO_URL` or `GITHUB_TOKEN`, restart the worker

## 9. Set up Linear

You need:

- a Linear account
- a team
- a project
- a personal API key for local testing

Get the API key from:

- `Settings > Account > Security & Access`

For local testing, `Full access` was the simplest option because Symphony needs to:

- read issues
- read and write comments
- update issue states

## 10. Configure Linear statuses

These are team-level statuses, not project-level.

Go to:

- team menu
- `Team settings`
- `Issue statuses & automations`

Statuses expected by our workflow:

- `In Progress`
- `Human Review`
- `Merging`
- `Rework`
- `Done`
- optionally `Duplicate`

We intentionally do not auto-start from `Todo` in the current workflow. A human moves the issue to `In Progress` when it is ready.

## 11. Use the correct Linear project slug

This was a real pitfall.

The project URL can contain a human-readable string, but the workflow may need the internal `slugId`.

In our setup the correct project slug was:

```text
f1c3a289681b
```

That value is already wired into:

- `elixir/WORKFLOW.local.md`
- `elixir/WORKFLOW.docker-worker.md`

If your team uses a different project, update those files.

## 12. How the Docker worker works

The worker path uses Symphony's native SSH worker support.

Symphony stays on Windows and connects over SSH to a local Linux container named:

- `symphony-linux-worker`

That container contains:

- Git
- `gh`
- `uv`
- Python
- Codex CLI
- an SSH server
- a persistent Docker volume mounted at `/workspaces`

The worker setup uses:

- a generated SSH keypair for Symphony-to-worker SSH
- host Codex auth mounted read-only
- a Git config file with your commit identity
- a GitHub token mounted as a file for `gh auth login --with-token`
- a profile script that exports `SOURCE_REPO_URL` to SSH login shells

Important implementation details:

- the Docker-worker `codex.command` must use:

```sh
env UV_CACHE_DIR=.uv-cache PIP_CACHE_DIR=.pip-cache codex ...
```

- do **not** start the command with bare inline assignments like:

```sh
UV_CACHE_DIR=.uv-cache codex ...
```

- Symphony prepends `exec` for remote launches, and `exec UV_CACHE_DIR=... codex ...` fails with exit code `127`

The worker also intentionally uses full Codex filesystem access:

- `thread_sandbox: danger-full-access`
- `turn_sandbox_policy.type: dangerFullAccess`

This is required because the safer workspace sandbox allowed file edits but still left `.git` effectively read-only for pull/commit/push flows.

## 13. How the helper scripts work

### `scripts/start-linux-worker.sh`

This script:

- creates `.symphony-docker/linux-worker`
- loads the repo-root `.env`
- generates an SSH keypair if missing
- prepares a worker Git config
- prepares a worker GitHub token file
- builds and starts the Linux worker
- generates an SSH config file for Symphony
- verifies worker-side GitHub auth up front

### `scripts/run-symphony-linux-worker.sh`

This script:

- loads the repo-root `.env`
- points Symphony at the generated SSH config using `SYMPHONY_SSH_CONFIG`
- starts Symphony with `elixir/WORKFLOW.docker-worker.md`

### `scripts/stop-linux-worker.sh`

This script:

- stops the Docker worker container
- safely handles older saved compose env files by backfilling missing token-path vars

### `scripts/run-local-symphony.sh`

This is the base launcher that:

- loads the repo-root `.env`
- fixes `PATH` so Git Bash wins over the WSL launcher on Windows
- runs the Elixir app with `mise exec -- escript`

## 14. Exact commands to run from Git Bash

Use Git Bash for these commands.

Start the worker:

```bash
cd /c/Users/<you>/Projects/<path>/symphony
./scripts/start-linux-worker.sh
```

Start Symphony:

```bash
./scripts/run-symphony-linux-worker.sh
```

Open the dashboard:

```text
http://127.0.0.1:4000/
```

When finished:

```bash
./scripts/stop-linux-worker.sh
```

## 15. End-to-end local task flow

Once Symphony is running:

1. Open your Linear project
2. Create or choose an issue
3. Add the issue to the configured project
4. Assign it to yourself
5. Move it to `In Progress`
6. Watch Symphony pick it up

What happens next:

- Symphony polls Linear
- Symphony claims the issue
- Symphony SSHes into the Linux worker
- the worker creates `/workspaces/<ISSUE-ID>`
- the worker clones `SOURCE_REPO_URL` into that workspace
- Codex runs there
- changes are committed, pushed, and attached to a PR if the flow succeeds

## 16. How to inspect work if something goes wrong

Because the worker is Linux-in-Docker, the live workspace is not a normal Windows folder you open directly in Cursor.

If you need to inspect it:

```bash
docker exec -it symphony-linux-worker bash
cd /workspaces
ls
```

Then inspect:

- the active issue workspace
- `git status`
- `git diff`
- validation artifacts

In normal use, the cleaner path is to inspect the pushed branch or PR.

## 17. Pitfalls we hit and how we fixed them

### Wrong `bash` on Windows

Windows initially resolved `bash` to:

```text
C:\Windows\System32\bash.exe
```

That is the WSL launcher, not Git Bash.

It caused:

```text
agent exited: :epipe
```

Fix:

- force Git Bash directories to the front of `PATH` in `scripts/run-local-symphony.sh`

### Old Codex CLI

We found an old binary here:

```text
C:\Users\mirco\.codex\.sandbox-bin\codex.exe
```

That old build was incompatible with the newer config format.

Fix:

- remove the outdated `codex.exe`
- keep `.sandbox-bin` itself because Codex still uses helper binaries there

### `LINEAR_ASSIGNEE=me` confusion

`me` resolves to the actual Linear user behind the API key.

If issues are not picked up, common real causes are:

- wrong `project_slug`
- issue not attached to the project
- issue not in an active state

### Issue not attached to the project

An issue can be assigned to you and still not belong to the project.

Symphony filters by project. If the Linear API says:

```text
project: null
```

that issue will not run.

### Windows `.git` permission failures

On the old Windows-local worker path:

- normal file edits could work
- Git metadata writes could still fail
- `Rework` was especially fragile because it required reset, sync, branch creation, and commit flow

This is the main reason we moved to the Linux worker path.

### Remote `codex.command` exit `127`

Root cause:

- using bare inline env assignments in `codex.command`
- Symphony wraps remote launch commands with `exec`

Bad:

```sh
UV_CACHE_DIR=.uv-cache codex ...
```

Good:

```sh
env UV_CACHE_DIR=.uv-cache codex ...
```

### Empty workspace with no repository checkout

Root causes we hit:

- `SOURCE_REPO_URL` was only present on the Windows host, not inside the Linux worker
- stale invalid issue workspaces were reused on retries

Fixes:

- `scripts/start-linux-worker.sh` now loads `.env` and passes `SOURCE_REPO_URL` into the container
- the worker entrypoint exports `SOURCE_REPO_URL` to SSH login shells
- `before_run` now self-heals a non-repo workspace by clearing it and recloning

### `SOURCE_REPO_URL must be set` in remote hooks

Root cause:

- the worker container had `SOURCE_REPO_URL`
- but SSH-launched `bash -lc` sessions did not inherit it automatically

Fix:

- write `/etc/profile.d/symphony-worker-env.sh` in the worker entrypoint

### GitHub token valid, but `gh auth status` still failed

Root cause:

- the token itself was valid
- but the worker was mounting a stale host `hosts.yml` directly onto `/root/.config/gh`
- that stale file overrode the fresh token login and could not be rewritten cleanly

Fix:

- stop mounting host GH config directly onto `/root/.config/gh`
- instead mount a seed `hosts.yml` file to `/run/symphony/gh_hosts.yml`
- copy it into a writable config dir during container startup
- if `GITHUB_TOKEN` exists, replace stale auth with a fresh `gh auth login --with-token`

### Invalid GitHub auth inside the worker

Meaning:

- `gh auth status` fails in the Linux worker
- clone may still work for public repos, but push, PR creation, labeling, and PR review automation will fail

Fix:

- set a valid `GITHUB_TOKEN` in `.env`
- restart the worker
- `scripts/start-linux-worker.sh` now fails early if worker-side GitHub auth is invalid

### Worktree writable but `.git` read-only

Meaning:

- Codex can edit normal files
- Git operations fail with errors like:
  - `cannot open '.git/FETCH_HEAD': Read-only file system`
  - `.git/index.lock: Read-only file system`

Root cause:

- the Docker worker was still using the safer workspace sandbox

Fix:

- use:
  - `thread_sandbox: danger-full-access`
  - `turn_sandbox_policy.type: dangerFullAccess`

This is intentional for the Linux worker path.

### Worker stop script failing on missing token-file mount variable

Root cause:

- an older saved `compose.env` existed from before the GitHub token mount was added
- `docker compose down` still parses the full compose file and failed on the missing variable

Fix:

- `scripts/stop-linux-worker.sh` now backfills the token-file path into a temporary env file before running `docker compose down`

### Rate-limit messages

In Symphony, lines like:

```text
rate limits updated: primary 5%
```

come from Codex, not Symphony.

Symphony is only displaying the upstream rate-limit snapshot reported by the active Codex session.

## 18. Recommendation for local workflow semantics

For your current workflow file:

- use `In Progress` for normal active work and continuation after a blocker is fixed
- use `Human Review` for pause / approval
- use `Merging` for landing

Be careful with `Rework`:

- the sample workflow semantics are closer to “new attempt” than “resume where we left off”
- if you want to preserve the current workspace and continue, `In Progress` is usually the safer state

## 19. Which workflows do we actually need?

For the current working setup, you only **need**:

- `elixir/WORKFLOW.docker-worker.md`

The other two exist for different reasons:

- `elixir/WORKFLOW.md`
  - upstream sample
  - keep it unchanged as a reference and because it is part of the original repo
- `elixir/WORKFLOW.local.md`
  - older Windows-local worker path
  - no longer recommended
  - keep only if you want a fallback/debug reference

So:

- for daily use with this setup: use only `WORKFLOW.docker-worker.md`
- for safety and repo hygiene: keep the upstream sample untouched
- optionally keep `WORKFLOW.local.md` as a fallback, but you do not need it operationally anymore

## 20. Production-ready recommendation

For team use, do **not** base the production setup on personal laptops, personal API keys, or personal Codex/GitHub sessions.

### Recommended production shape

- one central Symphony orchestrator
- one or more Linux workers reachable over SSH
- shared team-managed credentials
- stable storage for issue workspaces
- centralized logs and metrics

### Good Kubernetes mapping

Symphony already speaks in terms of SSH workers, so the cleanest Kubernetes mapping is:

- `Symphony orchestrator`
  - run as a `Deployment`
  - 1 replica to avoid split-brain polling/claiming unless you build explicit leader election around it
- `Worker pool`
  - run as a `StatefulSet` or a small set of stable worker pods
  - each worker pod runs:
    - `sshd`
    - Codex CLI
    - Git
    - `gh`
    - required language runtimes and package managers
  - each pod gets:
    - a stable DNS name
    - a persistent volume mounted at `/workspaces`
- `Headless Service`
  - gives workers stable DNS entries for `worker.ssh_hosts`

Why `StatefulSet` is preferable:

- stable pod identity
- stable DNS names for SSH targets
- easy per-worker persistent storage

### Credentials for production

Use team-owned credentials, not personal ones.

#### Linear

Recommended:

- create a dedicated Linear workspace member for Symphony, for example `Symphony Bot`
- generate the API key from that account
- assign work to that account, or use it only for orchestration depending on your workflow design

Avoid:

- personal Linear API keys from individual engineers

#### GitHub

Recommended options:

1. Dedicated machine user / bot account with repo access and a PAT stored in secrets
2. GitHub App installation tokens if you are ready to add token refresh plumbing

For the current `gh`-based workflow, the simplest production-ready path is usually:

- dedicated bot account
- PAT stored as a Kubernetes Secret
- mounted or injected as `GITHUB_TOKEN`

Avoid:

- personal PATs from engineers

#### Codex / OpenAI auth

Recommended:

- dedicated team or service account credentials for Codex/OpenAI
- inject them through Kubernetes Secrets
- do not reuse a developer’s personal `auth.json`

Avoid:

- mounting one engineer’s personal Codex login into production workers

### Secret management

Recommended:

- Kubernetes Secrets backed by an external secret manager
  - AWS Secrets Manager
  - GCP Secret Manager
  - Azure Key Vault
  - Vault

Store:

- Linear API key
- GitHub token
- Codex/OpenAI auth material
- SSH private keys if needed

Avoid:

- plaintext `.env` files in repos
- personal local keyrings as production sources of truth

### Storage

Recommended:

- one PVC per worker pod mounted at `/workspaces`
- optionally a retention/cleanup policy for stale issue workspaces

Avoid:

- ephemeral root filesystem only, unless you are comfortable losing in-progress workspaces on pod restart

### Networking

Recommended:

- internal-only worker SSH
- orchestrator-to-worker traffic restricted with `NetworkPolicy`
- outbound internet only where needed:
  - GitHub
  - Linear
  - package registries
  - Codex/OpenAI endpoints

### Observability

Recommended:

- central container logs
- dashboard behind internal auth
- alerts on:
  - worker auth failures
  - repeated workspace hook failures
  - repeated Git failures
  - repeated Codex startup failures

### Operational guidance

Recommended:

- pin worker images
- preinstall required runtimes
- use a canary environment before changing workflows
- keep local Windows testing and production workflow files separate

### Production credentials summary

For a real shared deployment, prefer:

- `LINEAR_API_KEY` from a dedicated Symphony Linear account
- `GITHUB_TOKEN` from a dedicated GitHub bot or machine user
- dedicated Codex/OpenAI auth owned by the team or platform account
- SSH keys generated specifically for orchestrator-to-worker communication

Not:

- personal Linear keys
- personal GitHub tokens
- personal Codex logins

## 21. Files you may need to edit

### `.env`

Update:

- `LINEAR_API_KEY`
- `LINEAR_ASSIGNEE`
- `SOURCE_REPO_URL`
- `GITHUB_TOKEN`
- `SYMPHONY_PORT`

### `elixir/WORKFLOW.docker-worker.md`

Update if needed:

- `tracker.project_slug`
- `agent.max_concurrent_agents`
- `worker.max_concurrent_agents_per_host`
- `codex.command` model selection

## 22. Short command checklist

For teammates who just want the commands:

```bash
cd /c/Users/<you>/Projects/<path>/symphony
./scripts/start-linux-worker.sh
./scripts/run-symphony-linux-worker.sh
```

Then:

- open `http://127.0.0.1:4000/`
- move the Linear issue to `In Progress`

When done:

```bash
./scripts/stop-linux-worker.sh
```
