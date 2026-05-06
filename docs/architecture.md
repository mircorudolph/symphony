# Architecture

## Local Working Setup

```mermaid
flowchart LR
    U[Developer on Windows]
    L[Linear Project]
    G[GitHub Repo]
    S[Symphony Orchestrator<br/>Windows host]
    W[Linux Docker Worker<br/>symphony-linux-worker]
    C[Codex CLI<br/>inside worker]
    V[/Persistent workspace volume<br/>/workspaces/]

    U -->|start scripts| S
    U -->|review PRs / inspect logs| G
    U -->|move issues to In Progress| L

    S -->|poll issues / update status| L
    S -->|SSH| W
    W -->|launch| C
    C -->|clone / commit / push / PR| G
    C -->|read / write issue workspace| V
    W -->|mount token / auth / git config| C
```

## Production Recommendation

```mermaid
flowchart TB
    subgraph Users[Team]
      Devs[Developers]
      Reviewers[Reviewers]
    end

    subgraph External[External Systems]
      Linear[Linear]
      GitHub[GitHub]
      OpenAI[Codex / OpenAI]
      Registry[Package Registries]
    end

    subgraph K8s[Kubernetes Cluster]
      Orch[Symphony Orchestrator Deployment<br/>1 replica]
      Headless[Headless Service<br/>worker DNS]

      subgraph Workers[Linux Worker StatefulSet]
        W1[worker-0<br/>sshd + codex + gh + git]
        W2[worker-1<br/>sshd + codex + gh + git]
        WN[worker-n<br/>sshd + codex + gh + git]
      end

      PV1[(PVC /workspaces worker-0)]
      PV2[(PVC /workspaces worker-1)]
      PVN[(PVC /workspaces worker-n)]

      Secrets[Kubernetes Secrets / External Secret Manager]
      Logs[Central Logs / Metrics / Alerts]
    end

    Devs -->|open / triage issues| Linear
    Reviewers -->|review PRs| GitHub

    Orch -->|poll / update issues| Linear
    Orch -->|SSH to stable worker hosts| Headless
    Headless --> W1
    Headless --> W2
    Headless --> WN

    W1 --> OpenAI
    W2 --> OpenAI
    WN --> OpenAI

    W1 --> GitHub
    W2 --> GitHub
    WN --> GitHub

    W1 --> Registry
    W2 --> Registry
    WN --> Registry

    W1 --- PV1
    W2 --- PV2
    WN --- PVN

    Secrets --> Orch
    Secrets --> W1
    Secrets --> W2
    Secrets --> WN

    Orch --> Logs
    W1 --> Logs
    W2 --> Logs
    WN --> Logs
```

## Credential Model

Use dedicated service identities:

- Linear: `Symphony Bot` workspace member
- GitHub: bot or machine user token, or GitHub App if you build token refresh
- Codex/OpenAI: team-owned or platform-owned service auth
- SSH: dedicated orchestrator-to-worker keypair

Avoid personal developer credentials in production.
