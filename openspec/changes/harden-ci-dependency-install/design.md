# Design

## Context

`.github/workflows/test.yml` has three jobs that need `.deps` (`test`, `compile`, `lint`). Each one repeats the same two steps: `actions/cache` on `.deps` (key `deps-<os>-emacs-<version>-<hash(Makefile)>`), then `make deps` on a cache miss. The cache step has `if: matrix.emacs != 'snapshot'`, so snapshot runs `make deps` every time. Jobs have `timeout-minutes: 10`. Emacs comes from `purcell/setup-emacs`, which installs it with Nix.

`make deps` runs `package-refresh-contents` against GNU ELPA, NonGNU ELPA and MELPA, then installs `plz` and `package-lint`. Emacs opens these connections through `url` → `open-network-stream` → `make-network-process`, which resolves the host with the system `getaddrinfo` and tries the returned addresses in order. The issue log shows the IPv6 address tried first ("Immediate connect fail for 2a04:…: Network is unreachable") and each archive taking about 2 minutes before it is given up. A normal `make deps` takes about 30 seconds. See proposal.md for the problem.

## Goals / Non-Goals

**Goals:**
- Snapshot jobs usually skip the network, like the stable jobs.
- When they do hit the network, an IPv6 problem does not break the install, and any other stall fails fast and is retried within the 10-minute job limit.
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

### 2. Prefer IPv4 through `/etc/gai.conf`

Before running `make deps`, the install step appends `precedence ::ffff:0:0/96 100` to `/etc/gai.conf` (with `sudo`). This makes `getaddrinfo` return IPv4 addresses before IPv6 ones, so Emacs tries IPv4 first.

- Why this works for Emacs: Emacs has no `url`/`package` setting to choose the address family, but `make-network-process` uses the order `getaddrinfo` returns. The Nix-built glibc used by the Nix Emacs reads the standard `/etc/gai.conf`.
- It affects only the throwaway runner and only the jobs that actually install; nothing outside CI changes.
- Alternative: force `:family 'ipv4` in Emacs (advice on `make-network-process` in the Makefile or a CI-only `--eval`). Rejected: invasive, touches the Makefile or duplicates its long command line.
- Alternative: disable IPv6 with `sysctl net.ipv6.conf.all.disable_ipv6=1`. Rejected: Emacs does not pass `AI_ADDRCONFIG`, so `getaddrinfo` would still return the AAAA address first and the connect would still fail the same way; reordering is what matters.
- Note: a line written in `gai.conf` replaces glibc's built-in precedence table. The one-line form is the common idiom for "prefer IPv4" and is all this throwaway runner needs.

We are not certain why Emacs did not fall back to IPv4 by itself after the immediate IPv6 failure (the 2-minute waits suggest something else stalls). That is why decision 3 exists independently of this one.

### 3. Time-limited retries in the install step

The install runs `make deps` up to 3 times. Each attempt is wrapped in `timeout 120`; between attempts it waits 10 seconds and deletes `.deps`, so a retry never builds on a partly unpacked package (which `package-installed-p` could treat as installed, and which `actions/cache` would then save). Each failed attempt prints a `::warning::` line with its exit status.

- Time budget: worst case 3 × 120 s + 2 × 10 s ≈ 6.3 minutes, leaving about 3.5 minutes of the 10-minute job for checkout, Emacs setup and the check, which take about 1–2 minutes today. 120 s is 4× the normal install time.
- Why the shell `timeout` and not `timeout-minutes`: steps inside a composite action cannot set `timeout-minutes`, and a step-level timeout would stop the whole step instead of allowing a retry.
- Alternative: tune Emacs's connect timeouts. Rejected: there is no simple variable for `make-network-process` connect timeouts in batch `package.el`, and it would need Makefile changes.
- Alternative: a retry action from the Marketplace (e.g. `nick-fields/retry`). Rejected: a new third-party dependency for a five-line loop.

### 4. One local composite action

New `.github/actions/install-deps/action.yml` with one input, `emacs-version`. Steps:
1. Compute the cache-key suffix: the ISO week when `emacs-version` is `snapshot`, empty otherwise (writes to `$GITHUB_OUTPUT`).
2. `actions/cache` on `.deps` with key `deps-${{ runner.os }}-emacs-${{ inputs.emacs-version }}-${{ hashFiles('Makefile') }}` plus the suffix (with a leading `-` only when non-empty).
3. On a cache miss: prefer IPv4 (decision 2), then the retry loop (decision 3), `shell: bash`.

Each job replaces its two steps with `uses: ./.github/actions/install-deps` and `with: emacs-version: ${{ matrix.emacs }}` (lint: `${{ env.EMACS_VERSION }}`). It runs after `actions/checkout`, which local actions need anyway.

- Why a composite action and not inline YAML: the retry loop plus the gai.conf line plus the week computation would be ~20 lines copied into three jobs; the action replaces about 30 lines of duplication with 3 short `uses:` blocks and keeps the logic in one place.
- Alternative: a shell script under `.github/scripts/` called from each job. Rejected: the cache step and the week key would still be duplicated in every job.
- Alternative: a `make deps-ci` target. Rejected: puts CI-only system changes (`sudo` on `/etc/gai.conf`) into the Makefile used locally.

## Risks / Trade-offs

- [The Nix glibc ignores `/etc/gai.conf`] → retries with per-attempt timeouts still bound the failure; the weekly cache still makes network runs rare. Verify on the first CI run by checking the install log no longer shows IPv6 connect failures.
- [A cached snapshot `.deps` misbehaves with a newer snapshot build] → at most one week; the job is non-blocking.
- [All three attempts fail during a real ELPA outage] → the step fails in about 6 minutes with a clear log, instead of hanging to the job limit; this is the intended outcome.
- [A first cache-miss run on 29.1/31.1 also goes through the new install path] → same `make deps` command, now with IPv4 preference and retries; no behaviour change on success.
