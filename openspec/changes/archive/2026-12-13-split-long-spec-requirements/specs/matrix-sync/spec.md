## ADDED Requirements

### Requirement: Continuous sync loop
Until stopped, the next sync SHALL start at once on success, or after the backoff delay on a handled error. Two syncs MUST never run at the same time. `neoment-sync-start` SHALL show `Synchronization started` and `neoment-sync-stop` SHALL show `Synchronization stopped`.

#### Scenario: Start while running
- **WHEN** `neoment-sync-start` is called while a sync request is in flight
- **THEN** no second concurrent sync request is issued

### Requirement: Sync response processing errors
An error while processing a sync response that is not contained to one event or one room SHALL be reported as a sync error, the sync token SHALL still advance to the response's `next_batch` when it is a string, and the loop SHALL continue.

#### Scenario: Processing error
- **WHEN** an error that is not contained to one event or one room is raised while a sync response with `next_batch` `s2` is processed
- **THEN** the error is reported as a sync error, the sync token is `s2`, and the next sync still starts

### Requirement: Non-local exit while processing a sync response
When processing a sync response is left by a non-local exit instead of an error, such as quitting the debugger that `debug-on-error` opened, the sync token SHALL NOT change and, while the loop is still running, the next sync SHALL be scheduled after 1 s, so the loop SHALL continue.

#### Scenario: Debugger quit during processing
- **WHEN** `debug-on-error` is `t`, an event of a sync response raises an error, and the user quits the debugger
- **THEN** the sync token is unchanged and a retry is scheduled after 1 s

#### Scenario: Non-local exit after the loop was stopped
- **WHEN** processing a sync response is left by a non-local exit after `neoment-sync-stop` was called
- **THEN** no further sync is scheduled

## REMOVED Requirements

### Requirement: Single continuous loop
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Continuous sync loop", "Sync response processing errors", "Non-local exit while processing a sync response", which hold its text and all of its scenarios.
