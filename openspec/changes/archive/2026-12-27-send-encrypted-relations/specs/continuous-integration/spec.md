# Spec Delta

## MODIFIED Requirements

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
