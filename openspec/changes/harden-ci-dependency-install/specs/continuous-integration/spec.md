## ADDED Requirements

### Requirement: Dependencies are cached on every Emacs version
The CI workflow SHALL reuse previously installed test dependencies instead of downloading them, on every Emacs version it runs, including the development snapshot. On the snapshot, the cached dependencies SHALL be reused for at most one calendar week before they are downloaded again.

#### Scenario: Stable release with a cache
- **WHEN** a job runs on Emacs 29.1 or the latest stable release and dependencies were cached for that version and the current Makefile
- **THEN** the job uses the cached dependencies and does not contact the package archives

#### Scenario: Snapshot within the same week
- **WHEN** a snapshot job runs and dependencies were cached by an earlier snapshot run in the same ISO week with the same Makefile
- **THEN** the job uses the cached dependencies and does not contact the package archives

#### Scenario: Snapshot in a new week
- **WHEN** the first snapshot job of a new ISO week runs
- **THEN** the job downloads the dependencies from the package archives and caches them for later runs that week

#### Scenario: Makefile changed
- **WHEN** a job runs after the Makefile changed
- **THEN** the job downloads the dependencies instead of using a cache made with the old Makefile

### Requirement: Dependency install tolerates unreachable IPv6
When the CI runner cannot reach the package archives over IPv6 but can reach them over IPv4, installing dependencies in CI SHALL still succeed without waiting for IPv6 connections to time out.

#### Scenario: IPv6 network unreachable
- **WHEN** a CI job installs dependencies and connections to `elpa.gnu.org` over IPv6 fail with "Network is unreachable"
- **THEN** the dependencies are downloaded over IPv4 and the job goes on to its check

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

### Requirement: Local dependency install is unchanged
`make deps` SHALL keep working on a developer machine exactly as before, with no CI-specific setup, retries or system changes.

#### Scenario: Developer runs make deps
- **WHEN** a developer runs `make deps` locally
- **THEN** it installs the dependencies into `.deps` as before and changes no system network settings
