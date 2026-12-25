# Contribution Guide

This repository (`Auto5GC` and its `5gc-deployments` submodule) follows
[Conventional Commits](https://www.conventionalcommits.org/) for all commit
messages. A well-formed history keeps the changelog derivable and makes
scenario/deployment changes traceable at a glance.

## Commit Message Format

```
<type>(<scope>): <subject>

[optional body]

[optional footer(s)]
```

- **type** — what kind of change (see table below). Mandatory.
- **scope** — what area was touched. Optional but recommended.
- **subject** — one-line summary in the imperative mood ("add", "fix", "drop" —
  not "added"/"fixed"). No trailing period. Prefer ≤ 72 characters.

### Types

| Type | Use for | Example |
|------|---------|---------|
| `feat` | New scenario, NF, tool capability, or skill | `feat(vonr): add 2.8.1-gamma scenario on official kamailio v6.1.3` |
| `fix` | Bug fix in an existing deployment/skill/config | `fix(volte): add missing TAC to avoid empty mme.tai (MME exit)` |
| `docs` | Documentation only (README, CONTRIBUTION, reference.md) | `docs: document open5gs scenario catalog in core-deploy reference` |
| `refactor` | Restructuring with no behavior change | `refactor(ims): unify pcscf init-script override handling` |
| `perf` | Performance/resource tuning of stacks | `perf(upf): pin 2.0 CPU / 4G memory limits for vonr UPF` |
| `test` | Test chains, env profiles, test-only tooling | `test(ue-test): add open5gs-volte-46099 provisioning env` |
| `build` | Image tags, compose wiring, volume/network layout | `build(kamailio): switch IMS images to swr docker_kamailio:v6.1.6` |
| `ci` | CI/CD, hooks, automation scripts | `ci: add submodule pointer check on push` |
| `chore` | Housekeeping that touches no deployable content | `chore: ignore runtime *.log of open5gs scenario dirs` |
| `revert` | Reverting a previous commit (`revert: <subject of reverted commit>`) | `revert: feat(vonr): add 2.8.1-beta scenario` |

### Scopes

Use the area vocabulary of this repo; keep scopes short and stable.

- **Main repo (`Auto5GC`)**: `skills`, `agents`, `submodules`, `docs`
- **`5gc-deployments` submodule**: vendor or scenario names — `open5gs`,
  `vonr`, `volte`, `vowifi`, `free5gc`, `oai`, `srslte`, `srsepc`, `ueransim`,
  `ims`, `mysql`, `dns`, `grafana`. Prefer the most specific one
  (e.g. `feat(volte-2.8.0-kamailio-6.1.6): ...` when introducing a new scenario dir).

### Subject and Body Rules

1. Subject: imperative mood, no trailing period, ≤ 72 chars.
2. Body (wrap at 72 columns) answers **what** and **why**, not how it was typed:
   - deployment changes: which NFs/IPs/images change and the observable effect
   - fixes: the failure signature first (e.g. `MME exits: "No mme.tai"`), then root cause
3. Do not put generated artifacts (logs, pcaps) under version control; if a fix
   depends on a log line, quote it in the body.

### Footers

- `BREAKING CHANGE: <what breaks and why>` — image tag swaps, IP-plan changes,
  compose renames that break existing workflows. Alternatively append `!` after
  the type (`feat(volte)!: ...`).
- `Refs: <url or issue>` / `Closes: <issue>` for cross-references
  (e.g. free5GC/OAI GitHub issues reproduced under `issues/`).
- `Submodule: 5gc-deployments@<short-sha>` — see below.

## Submodule Workflow (`5gc-deployments`)

The compose collection lives in the `5gc-deployments` submodule, so a change to
deployments is **two commits in two repos**:

1. Commit inside the submodule first:
   ```
   git -C 5gc-deployments add <files>
   git -C 5gc-deployments commit -m "feat(volte): add 2.8.0-kamailio-6.1.6 scenario"
   git -C 5gc-deployments push origin main
   ```
2. Then bump the pointer in the main repo and reference the submodule commit:
   ```
   git add 5gc-deployments
   git commit -m "feat(submodules): bump 5gc-deployments (volte-2.8.0-kamailio-6.1.6 scenario)

   Submodule: 5gc-deployments@5bc9e8d"
   git push origin main
   ```
Never edit files under `5gc-deployments/` from the main repo without stepping
into the submodule — the pointer bump and the submodule HEAD must match.

## Legacy Style (do not use for new commits)

Older history used sync-style messages (`[vmain] sync update: <date>`) and the
`[vmain]` prefix. New commits must use plain Conventional Commits as above; the
`[vmain]` prefix is retained only for reading history.

## Pull Requests

1. Branch from `main`: `feat/<topic>`, `fix/<topic>`, `docs/<topic>`.
2. One logical change per PR; a PR touching both repos contains the submodule
   pointer bump as its last commit.
3. The PR title reuses the commit subject; the description carries the body
   (failure signature → root cause → fix → verification evidence).
