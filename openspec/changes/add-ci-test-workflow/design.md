# Design

## Context

Observed locally (Emacs 32.0.50 snapshot, macOS):

- `Makefile` has `deps`, `test`, `compile` and `lint` targets. `deps` installs `plz` (GNU ELPA) and `package-lint` (MELPA) into `$(CURDIR)/.deps` (gitignored); the other targets load packages from there via `package-initialize`.
- `make test` on a checkout without `.deps/` runs 1016 tests with 3 failures (`neoment-http-backend-selection`, `neoment-http-matrix-error`, `neoment-http-network-failure`, all needing `plz`) and 1 skip (`neoment-http-plz-shutdown`). After `make deps`, all 1016 pass. So CI must install or restore deps before testing.
- `make compile` and `make lint` (`Lint: 0 problem(s)`) both pass after `make deps`. `make lint` needs `package-lint`; `make compile` works with or without `plz` (`neoment-http.el` uses `(require 'plz nil t)` plus `declare-function`).
- `make deps` always calls `package-refresh-contents`, even when both packages are already installed, so it contacts the archives on every invocation.
- `purcell/setup-emacs` (latest tag `v8.0`) installs Nix-built binaries from `nix-emacs-ci`, which offers `29.1` … `30.2`, `31.1`, `release-snapshot` and `snapshot`, and bundles the current GNU ELPA signing keys (so signature checks work on 29.1). Linux runners are supported.
- There is no `.github/` directory yet.

## Goals / Non-Goals

**Goals:**
- One workflow file, `.github/workflows/test.yml`, covering tests, byte-compilation and lint.
- Use only the existing `make` targets so CI and local runs behave the same.

**Non-Goals:**
- Changing the `Makefile`, the tests or any `.el` file.
- macOS runners, every intermediate Emacs release, or MELPA recipe checks.
- Making the 3 `plz`-dependent tests skip without `plz` (noted separately; not needed for CI because CI installs deps).

## Decisions

1. **Workflow name and triggers.** `name: CI`, `on: push: branches: [main]` and `on: pull_request`. The issue asks for exactly these triggers; `pull_request` (not `pull_request_target`) keeps fork PRs read-only. Add top-level `permissions: contents: read`. Add `concurrency` keyed on workflow and ref with `cancel-in-progress: true` for pull requests so superseded pushes do not queue runs.

2. **Version matrix: `29.1`, `31.1`, `snapshot`.** `29.1` is the `Package-Requires` minimum; `31.1` is the newest release in `nix-emacs-ci` at the time of writing (it is the newest version `package-lint`'s own CI tests). Pin the number rather than using `release-snapshot`, whose contents move and so does not mean "latest stable". `snapshot` is marked experimental via a matrix `include` with `experimental: true` and `continue-on-error: ${{ matrix.experimental }}` at the job level (the pattern `package-lint`'s CI uses). Alternative considered: also testing 29.4/30.2 — rejected as cost without much signal; the floor and the newest release bound the range. Bump `31.1` when a newer stable lands.

3. **Three jobs: `test`, `compile`, `lint`.**
   - `test`: matrix above; steps checkout → setup-emacs → cache → `make deps` (on cache miss) → `make test`.
   - `compile`: same matrix (snapshot experimental); `make compile`. Byte-compile warnings differ by Emacs version (new versions add warnings, old versions lack functions), so checking both 29.1 and the latest release is what catches real portability problems; snapshot is informative only.
   - `lint`: single job on `31.1`; `make lint`. checkdoc and `package-lint` results do not depend on the Emacs version in a useful way, so one run suffices.
   Separate jobs give each check its own status line on the PR and let them run in parallel. Alternative: one job running all three targets as steps — rejected because a test failure would hide compile/lint results. Including `compile` and `lint` (listed as "possible follow-ups" in the issue) is sensible: both already pass, add roughly a minute each, and catch the most common review findings. `fail-fast: false` on the matrices so one version's failure does not cancel the others.

4. **Cache `.deps/` and skip `make deps` on a hit.** Use `actions/cache` with `path: .deps`, `key: deps-${{ runner.os }}-emacs-${{ matrix.emacs }}-${{ hashFiles('Makefile') }}` (the lint job uses its fixed version). Keying on the Emacs version is required because `.deps/` holds `.elc` files compiled by that Emacs. Hashing `Makefile` refreshes the cache when the dependency list changes. Since `make deps` always runs `package-refresh-contents`, the cache only avoids network traffic if the step is conditional: `if: steps.deps-cache.outputs.cache-hit != 'true'`. The `snapshot` entries skip the cache step entirely (`if: matrix.emacs != 'snapshot'`) because the snapshot binary changes between runs and stale `.elc` files could misbehave. Alternative: changing `make deps` to skip the refresh when packages are installed — rejected to keep the change CI-only.

5. **Action versions.** `purcell/setup-emacs@v8.0` (pinned tag, not `@master`), and the current major tags of `actions/checkout` and `actions/cache` (`persist-credentials: false` on checkout, since no job pushes).

6. **Badge.** Insert `[![CI](https://github.com/Massolari/neoment.el/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/Massolari/neoment.el/actions/workflows/test.yml)` on its own line directly under `# Neoment for Emacs` in `README.md`.

## Risks / Trade-offs

- [Tests or compilation fail on 29.1 or 31.1 although they pass on the local 32.0.50 snapshot] → The first workflow run on the PR is the verification; fix genuine incompatibilities in the same PR only if trivial, otherwise report them and open a follow-up issue rather than weakening the checks.
- [Cache never refreshes `plz`/`package-lint` until the `Makefile` changes] → Acceptable: CI stays reproducible; changing the key (e.g. editing the `Makefile` dependency list or bumping a suffix) forces a refresh.
- [MELPA or GNU ELPA unavailable on a cache miss] → The run fails at `make deps`; re-run. Cache hits make this rare.
- [Timing-sensitive tests (local HTTP server in `neoment-http-url-test.el`, timers) flaking on shared runners] → Watch the first runs; if flaky, address in a follow-up.
- [`31.1` stops being the latest stable] → Bump the matrix entry; the badge and checks keep working meanwhile.
