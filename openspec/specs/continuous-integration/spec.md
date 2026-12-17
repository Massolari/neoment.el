# continuous-integration Specification

## Purpose

Runs the project's automated checks (ERT tests, byte-compilation and lint across the supported Emacs versions, plus strict OpenSpec validation of the specs and active changes) on every push to `main` and every pull request, and reports the result.

## Requirements

### Requirement: Checks run on pushes to main and on pull requests
The CI workflow SHALL run automatically on every push to the `main` branch and on every pull request.

#### Scenario: Pull request opened
- **WHEN** a pull request is opened or updated
- **THEN** the CI workflow runs against the pull request's code

#### Scenario: Push to main
- **WHEN** a commit is pushed to `main`
- **THEN** the CI workflow runs against that commit

#### Scenario: Push to another branch
- **WHEN** a commit is pushed to a branch other than `main` with no pull request open
- **THEN** the CI workflow does not run for that push

### Requirement: Test suite runs on the supported Emacs versions
The CI workflow SHALL run the full ERT suite, with the test dependencies installed, on Emacs 29.1 (the minimum the package declares), on the latest stable Emacs release, and on an Emacs development snapshot.

#### Scenario: Tests run on each version
- **WHEN** the CI workflow runs
- **THEN** the ERT suite runs once on Emacs 29.1, once on the latest stable release and once on the snapshot

#### Scenario: Dependency-backed tests run
- **WHEN** the ERT suite runs in CI
- **THEN** the tests that need the `plz` package run instead of failing or being skipped for lack of it

### Requirement: A failing test fails the workflow
The CI workflow SHALL report failure when any ERT test fails, or the suite cannot run, on Emacs 29.1 or on the latest stable release.

#### Scenario: Test fails on a supported release
- **WHEN** an ERT test fails on Emacs 29.1 or on the latest stable release
- **THEN** the workflow run is reported as failed

#### Scenario: All tests pass
- **WHEN** every ERT test passes on Emacs 29.1 and on the latest stable release
- **THEN** the test jobs are reported as successful

### Requirement: Snapshot results do not block
Failures on the Emacs development snapshot SHALL be visible in the run but SHALL NOT make the workflow run fail.

#### Scenario: Test fails only on the snapshot
- **WHEN** a check fails on the snapshot but passes on Emacs 29.1 and the latest stable release
- **THEN** the snapshot job shows the failure and the workflow run is still reported as successful

### Requirement: Byte-compilation is checked
The CI workflow SHALL byte-compile the package with warnings treated as errors on Emacs 29.1 and on the latest stable release, and report failure when compilation produces an error or warning.

#### Scenario: Compilation warning
- **WHEN** a source file produces a byte-compile warning on Emacs 29.1 or the latest stable release
- **THEN** the workflow run is reported as failed

### Requirement: Lint is checked
The CI workflow SHALL run checkdoc and `package-lint` on the package sources and report failure when either reports a problem.

#### Scenario: Lint problem
- **WHEN** checkdoc or `package-lint` reports a problem in a source file
- **THEN** the workflow run is reported as failed

### Requirement: README shows the CI status
`README.md` SHALL display a status badge for the CI workflow on `main` that links to the workflow's runs.

#### Scenario: Reading the README
- **WHEN** someone views `README.md` on GitHub
- **THEN** a badge near the title shows whether the latest CI run on `main` passed, and clicking it opens the workflow's runs

### Requirement: OpenSpec specs are validated strictly
The CI workflow SHALL validate every main spec and every active (non-archived) change under `openspec/` with OpenSpec's strict mode, and report failure when any of them has a validation error or warning. Informational notes SHALL NOT fail the workflow.

#### Scenario: Specs and changes are valid
- **WHEN** the CI workflow runs and every spec and active change passes strict validation
- **THEN** the validation job is reported as successful

#### Scenario: Strict-only problem
- **WHEN** a spec or active change has a problem that plain validation reports only as a warning, such as a requirement description longer than 500 characters
- **THEN** the validation job fails and the workflow run is reported as failed

#### Scenario: Validation error
- **WHEN** a spec or active change has a validation error, such as a requirement with no scenario
- **THEN** the validation job fails and the workflow run is reported as failed

#### Scenario: Informational note only
- **WHEN** validation reports only informational notes and no errors or warnings
- **THEN** the validation job is reported as successful

#### Scenario: Archived change
- **WHEN** a change under `openspec/changes/archive/` would not pass strict validation
- **THEN** the validation job is not affected by it

#### Scenario: Seeing what failed
- **WHEN** the validation job fails
- **THEN** its log names each failing spec or change and the problems found

### Requirement: Jobs have a time limit
Every job of the CI workflow SHALL have an explicit time limit of at most 15 minutes. A job that reaches it SHALL be stopped and reported as not successful.

#### Scenario: A job hangs
- **WHEN** a test hangs in a CI job
- **THEN** the job is stopped when it reaches its time limit, instead of after GitHub's default of 6 hours, and later runs on `main` can start
