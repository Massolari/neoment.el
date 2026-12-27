# continuous-integration Specification

## Purpose

Runs the project's automated checks (ERT tests, byte-compilation and lint across the supported Emacs versions, plus strict OpenSpec validation of the specs and active changes) on every push to `main` and every pull request, and reports the result. Also builds the encryption helper for the supported platforms, and publishes it as a release when its tag is pushed.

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

### Requirement: Dependencies are cached on every Emacs version
The CI workflow SHALL reuse previously installed test dependencies instead of downloading them, on every Emacs version it runs, including the development snapshot. On the snapshot, the cached dependencies SHALL be reused for at most one calendar week before they are downloaded again.

#### Scenario: Stable release with a cache
- **WHEN** a job runs on Emacs 29.1 or the latest stable release and dependencies were cached for that version and the current Makefile
- **THEN** the job uses the cached dependencies and does not contact the package archives

#### Scenario: Snapshot within the same week
- **WHEN** a snapshot job runs and a snapshot dependency cache for the current ISO week and the same Makefile is visible to its ref, that is, one created on the same ref (for example, an earlier run of the same pull request) or on the base branch
- **THEN** the job uses the cached dependencies and does not contact the package archives

#### Scenario: Snapshot in a new week
- **WHEN** a snapshot job runs and no snapshot dependency cache for the current ISO week and the same Makefile is visible to its ref (for example, the first run of a new week)
- **THEN** the job downloads the dependencies from the package archives and caches them for later runs on that ref that week

#### Scenario: Makefile changed
- **WHEN** a job runs after the Makefile changed
- **THEN** the job downloads the dependencies instead of using a cache made with the old Makefile

### Requirement: Dependency install retries transient failures within the job time limit
Installing dependencies in CI SHALL limit how long each attempt can take and retry a failed or timed-out attempt a small number of times. The worst case of all attempts together SHALL leave room for the job's check within the job's time limit.

#### Scenario: First attempt fails, retry succeeds
- **WHEN** the first attempt to install dependencies fails or exceeds its time limit and a later attempt succeeds
- **THEN** the job goes on to run its check and its result reflects only the check

#### Scenario: Every attempt fails
- **WHEN** every attempt to install dependencies fails
- **THEN** the dependency step fails, the job is reported as not successful, and the log shows each attempt's failure, all before the job's time limit is reached

#### Scenario: Failed attempt does not poison the cache
- **WHEN** an attempt fails part way through and a later attempt succeeds
- **THEN** the later attempt starts from an empty dependency directory, so the cached dependencies contain no partly installed package

#### Scenario: Failed cache restore does not poison the install
- **WHEN** restoring the dependency cache fails part way through, leaving a partly extracted dependency directory, and the install runs
- **THEN** the first attempt starts from an empty dependency directory, so the installed and cached dependencies contain no partly extracted package

#### Scenario: Attempt ignores the stop signal
- **WHEN** an attempt exceeds its time limit and does not stop when asked to
- **THEN** it is forcibly killed shortly afterwards, so the attempt's total time stays bounded

### Requirement: Local dependency install is unchanged
`make deps` SHALL keep working on a developer machine exactly as before, with no CI-specific setup, retries or system changes.

#### Scenario: Developer runs make deps
- **WHEN** a developer runs `make deps` locally
- **THEN** it installs the dependencies into `.deps` as before and changes no system network settings

### Requirement: Encryption helper is checked
On pushes to `main` and on pull requests that change `crypto/**`, the workflow that checks the helper, or an elisp file it lists, CI SHALL check the helper's formatting, lint it with warnings as errors, and run its tests with the committed dependency versions, and report failure when any of them fails. The workflow SHALL list the client files whose encryption code the test with the real helper runs, and their test files. The job SHALL have a time limit of at most 15 minutes.

#### Scenario: Helper changed
- **WHEN** a pull request changes a file in `crypto/`
- **THEN** the format, lint and test checks of the helper run

#### Scenario: Client side of the protocol changed
- **WHEN** a pull request changes only `neoment-crypto.el`, `test/neoment-crypto-test.el` or another elisp file that the workflow lists, such as `neoment-compose.el`
- **THEN** the checks of the helper run

#### Scenario: Only unrelated elisp changed
- **WHEN** a pull request changes only elisp files that the workflow does not list
- **THEN** no check of the helper runs

#### Scenario: Outdated lock file
- **WHEN** `Cargo.toml` changes a dependency and `Cargo.lock` is not updated
- **THEN** the check fails

### Requirement: Client is tested against the real helper
The CI job that checks the helper SHALL build it, install Emacs with the test dependencies, and run the ERT tests of `neoment-crypto.el`, including the one that uses the real helper. The job SHALL fail when that test fails or cannot run because the helper is missing. Without a built helper, `make test` SHALL skip that test and pass.

#### Scenario: Both ends disagree
- **WHEN** a change makes the helper answer in a way that `neoment-crypto.el` does not accept
- **THEN** the job fails

#### Scenario: Helper binary missing in CI
- **WHEN** the job runs the ERT tests and the built helper is not where the test looks for it
- **THEN** the test fails instead of being skipped

#### Scenario: Developer without Rust
- **WHEN** a developer without a built helper runs `make test`
- **THEN** the test of the real helper is skipped and the suite passes

### Requirement: Helper releases are built in CI
Pushing a tag `crypto-v<version>` SHALL build the encryption helper with the committed dependency versions for Linux (x86_64 and aarch64), macOS (x86_64 and aarch64) and Windows (x86_64), and publish a GitHub release for the tag with the five programs and a `SHA256SUMS` file that names each. The release SHALL NOT be marked as the repository's latest release. When a build or check fails, or the tag is not the version of the helper, nothing SHALL be published.

#### Scenario: Release
- **WHEN** the tag `crypto-v0.4.0` is pushed on a commit whose helper has the version 0.4.0
- **THEN** the release `crypto-v0.4.0` has six files, and `sha256sum -c SHA256SUMS` accepts the five programs

#### Scenario: Wrong tag
- **WHEN** the tag `crypto-v0.4.1` is pushed on a commit whose helper has the version 0.4.0
- **THEN** the workflow fails and no release exists

#### Scenario: One platform fails
- **WHEN** the build for Windows fails
- **THEN** no release exists, not even one with the other four programs

### Requirement: Released programs run without other files
Each released program SHALL need no library that is not part of its operating system. The one for Linux SHALL be statically linked, so that it does not depend on the C library of the distribution. Before it is published, each program SHALL pass the tests of the helper on its own operating system and architecture, and SHALL answer `hello` with the protocol version its version names.

#### Scenario: Distribution without glibc
- **WHEN** the program for Linux runs on a distribution with musl, or with an older glibc than the one of the build machine
- **THEN** it answers `hello`

#### Scenario: Protocol differs from the version
- **WHEN** a built program with the version 0.4.0 answers protocol 5
- **THEN** the workflow fails

### Requirement: Release workflow is tried on pull requests
A pull request that changes `crypto/**` or the release workflow SHALL run the same builds and checks for the five targets, up to the checksums, and SHALL NOT create a tag or a release.

#### Scenario: Pull request
- **WHEN** a pull request changes `crypto/Cargo.toml`
- **THEN** the five programs and their checksums are built and can be downloaded from the run, and no release is created

#### Scenario: Unrelated pull request
- **WHEN** a pull request changes only elisp files
- **THEN** the release workflow does not run

### Requirement: Release workflow has minimal permissions
The jobs of the release workflow that run code of the repository or of its dependencies SHALL have read access to the repository only. Write access SHALL be limited to one job that runs only for a pushed tag, runs no such code, and only publishes the files the other jobs made. Builds for a release SHALL NOT use a cache written by other runs. Every job SHALL have a time limit of at most 30 minutes.

#### Scenario: Pull request
- **WHEN** the workflow runs for a pull request
- **THEN** no job that runs has write access to the repository

#### Scenario: Dependency with a malicious build script
- **WHEN** a dependency runs code during the build of a release
- **THEN** the token of that job cannot change the repository or its releases

### Requirement: Client and release name the same programs
The tests of the client SHALL fail when a program that `neoment-crypto-install` can choose is not one that the release workflow builds, or the other way around.

#### Scenario: Target renamed
- **WHEN** a target is renamed in the release workflow only
- **THEN** a test of the client fails
