# Spec Delta

## ADDED Requirements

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
