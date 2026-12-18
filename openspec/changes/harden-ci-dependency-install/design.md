# Design

## Context

`.github/workflows/test.yml` has three jobs that need `.deps` (`test`, `compile`, `lint`). Each one repeats the same two steps: `actions/cache` on `.deps` (key `deps-<os>-emacs-<version>-<hash(Makefile)>`), then `make deps` on a cache miss. The cache step has `if: matrix.emacs != 'snapshot'`, so snapshot runs `make deps` every time. Jobs have `timeout-minutes: 10`. Emacs comes from `purcell/setup-emacs`, which installs it with Nix.

`make deps` runs `package-refresh-contents` against GNU ELPA, NonGNU ELPA and MELPA, then installs `plz` and `package-lint`. In the failing runs, connecting to GNU ELPA and NonGNU ELPA failed or stalled, and each archive took about 2 minutes before it was given up. A normal `make deps` takes about 30 seconds. The root cause of these failures and stalls is unknown; they look transient, since the same install normally succeeds on the same runners. See proposal.md for the problem.

An earlier draft attributed the failures to IPv6, based on an "Immediate connect fail for 2a04:4e42:…: Network is unreachable" line in the log. That line is curl verbose output from the Nix installer inside `purcell/setup-emacs` (Fastly, `2a04:4e42::/32`), not from Emacs; `elpa.gnu.org`'s AAAA record is `2001:470:142::89`, and the runner never has an IPv6 route while ELPA installs normally succeed. Preferring IPv4 (through `/etc/gai.conf`) would therefore most likely be a no-op, so this design does not do it.

So the fix does not try to remove the cause. It makes network installs rare (decision 1) and bounds and recovers from a stall when one happens (decision 2).

## Goals / Non-Goals

**Goals:**
- Snapshot jobs usually skip the network, like the stable jobs.
- When they do hit the network, a failed or stalled install fails fast and is retried within the 10-minute job limit.
- The cache + install logic is written once.

**Non-Goals:**
- Changing the Makefile, `make deps` behaviour, or the set of archives and packages.
- Changing the job time limit or the snapshot `continue-on-error` policy.
- Pinning dependency versions.

## Decisions

### 1. Cache `.deps` on snapshot with a weekly key

Snapshot uses the same cache step as the other versions, with the current ISO week (`date -u +%G-W%V`) appended to its key: `deps-<os>-emacs-snapshot-<hash(Makefile)>-<week>`. No `restore-keys`, so a new week always starts clean. The stable keys stay exactly as they are today, so existing caches keep hitting.

- Why weekly: the snapshot is meant to catch breakage against current Emacs and current packages; a week bounds staleness while cutting network use to roughly one run per week per job. Most runs then never touch ELPA, which removes most of the failures on its own.
- Alternative: key on the snapshot's `emacs-version`. Rejected: the snapshot version string rarely changes between daily builds (e.g. `31.0.50`), so it would almost never refresh; and computing it needs an extra Emacs call.
- Alternative: daily key. Rejected: still one network run per job per day, for little benefit.
- `.elc` files in `.deps` are compiled by the snapshot build that filled the cache. Byte-code is forward compatible within a development series, and the weekly rotation limits the window; if it ever breaks, the next week recovers it, and the job is `continue-on-error`.

### 2. Time-limited retries in the install step

The install runs `make deps` up to 3 times. Each attempt is wrapped in `timeout -k 10 120`: `make deps` gets SIGTERM after 120 s, and SIGKILL 10 s later if it is still running (for example, if it ignores SIGTERM). Before every attempt, including the first, the step deletes `.deps`, so no attempt builds on a partly unpacked package, whether it comes from a failed earlier attempt or from a cache restore that failed part way through extraction (`package-installed-p` could treat such a package as installed, and `actions/cache` would then save it). Before each retry (not the first attempt) it waits 10 seconds. Each failed attempt prints a `::warning::` line with its exit status.

- Time budget: worst case 3 × 130 s + 2 × 10 s = 410 s ≈ 6.8 minutes, leaving about 3 minutes of the 10-minute job for checkout, Emacs setup and the check, which take about 1–2 minutes today. 120 s is 4× the normal install time.
- Why the shell `timeout` and not `timeout-minutes`: steps inside a composite action cannot set `timeout-minutes`, and a step-level timeout would stop the whole step instead of allowing a retry.
- Alternative: tune Emacs's connect timeouts. Rejected: there is no simple variable for `make-network-process` connect timeouts in batch `package.el`, and it would need Makefile changes.
- Alternative: a retry action from the Marketplace (e.g. `nick-fields/retry`). Rejected: a new third-party dependency for a five-line loop.

### 3. One local composite action

New `.github/actions/install-deps/action.yml` with one input, `emacs-version`. Steps:
1. Compute the cache-key suffix: the ISO week when `emacs-version` is `snapshot`, empty otherwise (writes to `$GITHUB_OUTPUT`).
2. `actions/cache` on `.deps` with key `deps-${{ runner.os }}-emacs-${{ inputs.emacs-version }}-${{ hashFiles('Makefile') }}` plus the suffix (with a leading `-` only when non-empty).
3. On a cache miss: the retry loop (decision 2), `shell: bash`.

Each job replaces its two steps with `uses: ./.github/actions/install-deps` and `with: emacs-version: ${{ matrix.emacs }}` (lint: `${{ env.EMACS_VERSION }}`). It runs after `actions/checkout`, which local actions need anyway.

- Why a composite action and not inline YAML: the retry loop plus the week computation would be ~20 lines copied into three jobs; the action replaces about 30 lines of duplication with 3 short `uses:` blocks and keeps the logic in one place.
- Alternative: a shell script under `.github/scripts/` called from each job. Rejected: the cache step and the week key would still be duplicated in every job.
- Alternative: a `make deps-ci` target. Rejected: puts CI-only retry logic into the Makefile used locally, and the cache step would still live in the workflow.

## Risks / Trade-offs

- [The unknown cause of the ELPA failures persists for longer than one attempt window] → the weekly cache still makes network runs rare, and the step fails within its time budget instead of hanging; the snapshot job is non-blocking.
- [A cached snapshot `.deps` misbehaves with a newer snapshot build] → at most one week; the job is non-blocking.
- [All three attempts fail during a real ELPA outage] → the step fails in about 7 minutes with a clear log, instead of hanging to the job limit; this is the intended outcome.
- [A first cache-miss run on 29.1/31.1 also goes through the new install path] → same `make deps` command, now with retries; no behaviour change on success.
