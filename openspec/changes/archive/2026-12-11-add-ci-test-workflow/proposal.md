# Proposal

## Why

There is no CI: the ERT suite in `test/` (1016 tests) only runs when someone remembers to run `make test` locally, so a regression, a byte-compile warning or a lint problem can land on `main` unnoticed. Issue #187 asks for a GitHub Actions workflow that runs the suite on every push to `main` and every pull request.

## What Changes

- Add `.github/workflows/test.yml`, triggered on `push` to `main` and on `pull_request`.
- Run the ERT suite (`make deps`, then `make test`) on a matrix of Emacs versions installed with `purcell/setup-emacs`: `29.1` (the minimum in `Package-Requires`), `31.1` (the latest stable release available in `nix-emacs-ci`) and `snapshot` (allowed to fail).
- Also run the two follow-ups the issue suggests, as separate jobs in the same workflow, since both already pass locally and cost little:
  - `make compile` (byte-compile with `byte-compile-error-on-warn`) on the same version matrix, snapshot allowed to fail.
  - `make lint` (checkdoc and `package-lint` via `test/lint.el`) once, on the latest stable release.
- Cache `.deps/` keyed on the Emacs version (and the `Makefile`), and skip `make deps` on a cache hit so runs do not contact MELPA/GNU ELPA every time.
- Add a workflow status badge at the top of `README.md`.

No Emacs Lisp code and no `Makefile` target changes.

## Capabilities

### New Capabilities

- `continuous-integration`: automated checks (tests, byte-compilation, lint) that run on pushes to `main` and on pull requests across the supported Emacs versions, and the status they report.

### Modified Capabilities

None.

## Impact

- New file: `.github/workflows/test.yml`.
- `README.md`: status badge near the title.
- External: GitHub Actions, `purcell/setup-emacs` (Nix-based Emacs binaries), `actions/checkout`, `actions/cache`; `make deps` downloads `plz` (GNU ELPA) and `package-lint` (MELPA) on a cache miss.
- `make test` needs `make deps` first: on a checkout without `.deps/`, 3 tests fail (they need `plz`), so the workflow must always run (or restore) deps before testing.
