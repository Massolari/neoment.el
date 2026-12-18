# Proposal

## Why

The `compile (snapshot)` and `test (snapshot)` CI jobs sometimes fail in `make deps` before any project code runs (issue #248). Emacs on the runner tries GNU ELPA and NonGNU ELPA over IPv6, gets "Network is unreachable", and each archive takes about 2 minutes to give up. `plz` comes from GNU ELPA, so the install fails. Snapshot jobs skip the `.deps` cache, so they hit the network on every run. Because snapshot jobs are `continue-on-error`, the run still passes, but the PR shows red checks that look like real failures.

## What Changes

- Cache `.deps` for the snapshot jobs too, under a key that changes every ISO week, so snapshot usually restores dependencies from the cache and still gets fresh ones about once a week.
- Before installing dependencies in CI, make the runner prefer IPv4 when resolving host names, so Emacs connects to the package archives over IPv4 first.
- Run the CI dependency install with a per-attempt time limit and retry it a few times with a short pause, so a stalled or failed download fails fast and is retried, and the whole step still fits in the job's 10-minute limit.
- Move the duplicated "cache + install dependencies" steps of the `test`, `compile` and `lint` jobs into one local composite action, so the retry and IPv4 logic is written once.
- The Makefile `deps` target does not change; `make deps` keeps working locally as before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `continuous-integration`: adds requirements that CI dependency installation is cached on every Emacs version (with weekly refresh on the snapshot), tolerates an unreachable IPv6 network, and retries transient failures within the job time limit.

## Impact

- `.github/workflows/test.yml`: the `test`, `compile` and `lint` jobs replace their `Cache dependencies` and `Install dependencies` steps with a call to the new local action.
- New `.github/actions/install-deps/action.yml` (composite action).
- GitHub Actions cache: one extra `.deps` entry per week for snapshot (small; old ones expire under GitHub's normal eviction). Existing cache keys for 29.1 and 31.1 stay the same, so their caches remain valid.
- No change to the package code, the Makefile, or local development.
