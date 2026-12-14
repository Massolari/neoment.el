# Proposal

## Why

The specs and in-flight changes under `openspec/` have drifted out of `openspec validate --strict` compliance before (e.g. requirements longer than 500 characters, deltas that no longer match the main spec), and commit 9591ca8 had to fix that by hand. Nothing stops it from happening again: CI only runs tests, byte-compilation and lint, and strict-only problems (warnings) make plain `openspec validate` exit 0. Gating pull requests on strict validation keeps the specs usable by the OpenSpec workflow at all times.

## What Changes

- Confirm the repository passes `openspec validate --all --strict` today and fix anything that does not (as of this proposal it passes: 24 of 24 items, with one informational note on the `space-avatar` change).
- Add a CI job that installs the OpenSpec CLI and runs `openspec validate --all --strict --no-interactive` on every push to `main` and every pull request, failing the workflow when any spec or active change has an error or warning.
- Document the check (and how to run it locally) for contributors.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `continuous-integration`: adds a requirement that the CI workflow validates all OpenSpec specs and active changes in strict mode and reports failure when validation does not pass; the capability's purpose now covers that check too.

## Impact

- `.github/workflows/test.yml`: new `openspec` job (Node.js setup + pinned OpenSpec CLI install + strict validate). No change to the existing `test`, `compile` and `lint` jobs.
- New CI dependency: the OpenSpec CLI from npm, pinned to the version used locally (2.4.1).
- Contributor docs (README or CONTRIBUTING) gain a line on running the check locally.
- Every future spec or change edit must pass strict validation before merge; the archived changes under `openspec/changes/archive/` are not part of `--all` and are unaffected.
- No Emacs Lisp code changes.
