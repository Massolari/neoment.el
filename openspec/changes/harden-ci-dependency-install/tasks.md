# Tasks

## 1. Composite install action

- [x] 1.1 Create `.github/actions/install-deps/action.yml` (composite, input `emacs-version`) with a step that writes the cache-key suffix to `$GITHUB_OUTPUT`: `date -u +%G-W%V` when the input is `snapshot`, empty otherwise; verify locally that the shell snippet prints e.g. `2026-W51` for `snapshot` and nothing for `31.1`
- [x] 1.2 Add the `actions/cache@v6` step on `.deps` with key `deps-${{ runner.os }}-emacs-${{ inputs.emacs-version }}-${{ hashFiles('Makefile') }}` plus `-<suffix>` only when the suffix is non-empty, and no `restore-keys`; verify by reading that the stable key is byte-for-byte the key `test.yml` uses today
- [x] 1.3 Add the install step (`shell: bash`, `if:` cache miss) that appends `precedence ::ffff:0:0/96 100` to `/etc/gai.conf` via `sudo tee -a`, then runs `make deps` up to 3 times, each under `timeout 120`, with `rm -rf .deps` and a 10 s pause before each retry and a `::warning::` line per failed attempt, exiting non-zero if all fail; verify the loop logic locally by running it with `make deps` replaced by `false` (3 warnings, non-zero exit, about 20 s) and by `true` (one attempt, exit 0)

## 2. Use the action in the workflow

- [x] 2.1 In `.github/workflows/test.yml`, replace the `Cache dependencies` and `Install dependencies` steps of the `test` and `compile` jobs with `uses: ./.github/actions/install-deps` and `emacs-version: ${{ matrix.emacs }}` (dropping the `matrix.emacs != 'snapshot'` condition), and of the `lint` job with `emacs-version: ${{ env.EMACS_VERSION }}`; verify with `actionlint` (if available) or by YAML-parsing both files, and that no job still references `steps.deps-cache`
- [x] 2.2 Confirm the Makefile is unchanged (`git diff --exit-code Makefile`) and that `make deps` still runs locally into `.deps`

## 3. Verify in CI

- [ ] 3.1 Push the branch and check the PR run: all jobs pass; snapshot jobs show a cache save on the first run, the install log shows no "Network is unreachable" for ELPA; a re-run of the snapshot jobs shows a cache hit and skips `make deps`
- [x] 3.2 Run `openspec validate --all --strict --no-interactive` and verify it passes
