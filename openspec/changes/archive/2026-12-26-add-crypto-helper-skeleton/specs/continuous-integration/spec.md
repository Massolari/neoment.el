# Spec Delta

## ADDED Requirements

### Requirement: Encryption helper is checked
On pushes to `main` and on pull requests that change `crypto/**`, `neoment-crypto.el`, `test/neoment-crypto-test.el` or the workflow that checks them, CI SHALL check the helper's formatting, lint it with warnings as errors, and run its tests with the committed dependency versions, and report failure when any of them fails. The job SHALL have a time limit of at most 15 minutes.

#### Scenario: Helper changed
- **WHEN** a pull request changes a file in `crypto/`
- **THEN** the format, lint and test checks of the helper run

#### Scenario: Client side of the protocol changed
- **WHEN** a pull request changes only `neoment-crypto.el` or `test/neoment-crypto-test.el`
- **THEN** the checks of the helper run

#### Scenario: Only unrelated elisp changed
- **WHEN** a pull request changes only elisp files other than `neoment-crypto.el` and its test file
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
