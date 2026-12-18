# Proposal

## Why

The `compile (snapshot)` and `test (snapshot)` CI jobs sometimes fail in `make deps` before any project code runs (issue #248). Connections to GNU ELPA and NonGNU ELPA fail or stall, each archive takes about 2 minutes to give up, and because `plz` comes from GNU ELPA the install fails. The root cause of these connection failures and stalls is unknown and looks transient: the same install normally succeeds on the same runners. Snapshot jobs skip the `.deps` cache, so they hit the network on every run and see every such failure. Because snapshot jobs are `continue-on-error`, the run still passes, but the PR shows red checks that look like real failures.

An earlier draft of this change also made the runner prefer IPv4, based on an "Immediate connect fail for 2a04:4e42:…: Network is unreachable" line in the failing log. Review showed that line was misread: it is curl output from the Nix installer inside `purcell/setup-emacs` (a Fastly address), not from Emacs; `elpa.gnu.org`'s IPv6 address is different, and the runner never has an IPv6 route while ELPA installs normally succeed. IPv4 preference was therefore dropped as a likely no-op.

## What Changes

- Cache `.deps` for the snapshot jobs too, under a key that changes every ISO week, so snapshot usually restores dependencies from the cache and still gets fresh ones about once a week. This makes network installs rare.
- Run the CI dependency install with a per-attempt time limit and retry it a few times with a short pause, so a stalled or failed download fails fast and is retried, and the whole step still fits in the job's 10-minute limit. This bounds and recovers from the remaining transient failures.
- Move the duplicated "cache + install dependencies" steps of the `test`, `compile` and `lint` jobs into one local composite action, so the retry logic is written once.
- The Makefile `deps` target does not change; `make deps` keeps working locally as before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `continuous-integration`: adds requirements that CI dependency installation is cached on every Emacs version (with weekly refresh on the snapshot) and retries transient failures within the job time limit.

## Impact

- `.github/workflows/test.yml`: the `test`, `compile` and `lint` jobs replace their `Cache dependencies` and `Install dependencies` steps with a call to the new local action.
- New `.github/actions/install-deps/action.yml` (composite action).
- GitHub Actions cache: one extra `.deps` entry per week for snapshot (small; old ones expire under GitHub's normal eviction). Existing cache keys for 29.1 and 31.1 stay the same, so their caches remain valid.
- No change to the package code, the Makefile, or local development.
