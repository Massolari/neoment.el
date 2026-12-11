# Tasks

## 1. Workflow

- [x] 1.1 Create `.github/workflows/test.yml` with `name: CI`, triggers `push` (branches `main`) and `pull_request`, `permissions: contents: read` and a `concurrency` group that cancels superseded pull-request runs (design decision 1); verify the file parses with `python3 -c 'import yaml,sys; yaml.safe_load(open(".github/workflows/test.yml"))'` (and `actionlint` if installed)
- [x] 1.2 Add the `test` job: `ubuntu-latest`, matrix `emacs: [29.1, 31.1]` with `experimental: false` plus an `include` of `snapshot` with `experimental: true`, `fail-fast: false`, `continue-on-error: ${{ matrix.experimental }}`; steps `actions/checkout` (`persist-credentials: false`), `purcell/setup-emacs@v8.0` with `version: ${{ matrix.emacs }}`, the `.deps` cache, `make deps` and `make test` (design decisions 2–5); verify by reading the job that a failing `make test` on 29.1/31.1 fails the job and the snapshot entry is the only `continue-on-error` one
- [x] 1.3 Add the `.deps` cache step (id `deps-cache`, `path: .deps`, key `deps-${{ runner.os }}-emacs-${{ matrix.emacs }}-${{ hashFiles('Makefile') }}`), skipped for `snapshot`, and make `make deps` run only when `steps.deps-cache.outputs.cache-hit != 'true'` (design decision 4); verify that for `snapshot` the cache step is skipped and `make deps` still runs
- [x] 1.4 Add the `compile` job with the same matrix, setup, cache and deps steps, running `make compile` (design decision 3); verify locally that `make compile` exits 0 after `make deps`
- [x] 1.5 Add the `lint` job on Emacs `31.1` only, with the same setup, cache and deps steps, running `make lint`; verify locally that `make lint` prints `Lint: 0 problem(s)` and exits 0

## 2. README badge

- [x] 2.1 Add `[![CI](https://github.com/Massolari/neoment.el/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/Massolari/neoment.el/actions/workflows/test.yml)` on its own line under `# Neoment for Emacs` in `README.md`, and mention in the `## Development` section that CI runs `make test`, `make compile` and `make lint` on Emacs 29.1, 31.1 and snapshot; verify the badge URL path matches the workflow file name

## 3. Verification

- [x] 3.1 Run `make deps && make test && make compile && make lint` locally and confirm all exit 0 (1016 tests, 0 unexpected), so CI failures can only come from version differences
- [x] 3.2 After the PR is opened, confirm on the PR's checks that the `test` and `compile` jobs ran on 29.1, 31.1 and snapshot and the `lint` job ran once, that 29.1 and 31.1 pass, and that a re-run restores `.deps` from the cache and skips `make deps`; if 29.1 or 31.1 fail for a genuine incompatibility, fix it if trivial or record it in a follow-up issue (design, Risks)
