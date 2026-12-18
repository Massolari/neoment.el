## ADDED Requirements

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
