# Design

## Context

`.github/workflows/test.yml` (workflow name `CI`) has three jobs — `test`, `compile`, `lint` — all Emacs-based, triggered on pushes to `main` and on pull requests. The OpenSpec CLI is not used in CI today; locally it is installed through Homebrew at 2.4.1. It is published on npm as `@fission-ai/openspec` (2.4.1 exists, requires Node.js >= 22.20.0, exposes the `openspec` binary).

Observed CLI behavior (2.4.1), checked against a copy of this repo:

- `openspec validate --all --strict --no-interactive` exits 0 on the current tree (24/24 items; one `INFO` on `space-avatar`).
- With one requirement padded past 500 characters, the same command exits 1, while the non-strict form exits 0 — so `--strict` is what makes the gate catch warnings.
- `--all` covers main specs and active changes; `openspec/changes/archive/` is only checked by the separate `--archived` flag.

## Goals / Non-Goals

**Goals:**
- One fast, Emacs-independent CI job that runs the exact command contributors run locally.
- Reproducible results: the CI CLI version does not float.

**Non-Goals:**
- Validating archived changes (`--archived`).
- Resolving the `space-avatar` "archive would refuse this delta" `INFO`: it does not fail strict validation and belongs to that change's own archive step.
- A Makefile target or pre-commit hook (could follow later; not needed for the gate).

## Decisions

- **Separate `openspec` job in the existing `CI` workflow**, not a new workflow file. It inherits the same triggers, concurrency group and `permissions: contents: read`, and the README badge (which tracks `test.yml`) reflects it automatically. Alternative — a separate `openspec.yml` — would need its own badge and duplicate trigger config.
- **Install via `actions/setup-node` + `npm install -g @fission-ai/openspec@2.4.1`.** Pinned to the version used locally so CI and local runs agree; bumping is a deliberate one-line edit. Alternative `npx @fission-ai/openspec@latest` floats and could start failing PRs on a CLI release with stricter rules unrelated to the PR. Node version: 22 (LTS line satisfying `>=22.20.0`; setup-node resolves the latest 22.x).
- **Command: `openspec validate --all --strict --no-interactive`.** `--no-interactive` guarantees no prompt can hang the runner. Default human-readable output is kept (not `--json`) because it names each failing item and its findings in the job log, which satisfies the "seeing what failed" scenario.
- **Single run, no matrix, no `continue-on-error`.** Spec validation does not depend on the Emacs version, and a failure must fail the run.
- **Action versions follow the file's existing convention** (`actions/checkout@v7` with `persist-credentials: false`); use the current major of `actions/setup-node` at implementation time.

## Risks / Trade-offs

- [A pinned CLI drifts behind local installs, so a spec passes locally on a newer CLI but fails in CI, or vice versa] → Document the pinned version next to the local-run instructions; bump the pin deliberately when upgrading locally.
- [npm registry outage blocks merges] → Acceptable for a small project; re-run the job. Caching the global install is not worth the complexity for a ~seconds install.
- [Adding the gate makes every spec edit stricter] → Intended; `main` already passes, so the job lands green.

## Migration Plan

Land the job on a PR; it must pass on that PR (proving the tree is clean under the pinned CLI). Rollback is deleting the job. If the repository uses branch protection with required checks, the maintainer adds the new `openspec` check to the required list after merge (manual GitHub setting, outside the repo).
