# Spec Delta

## MODIFIED Requirements

### Requirement: Single continuous loop
Until stopped, the next sync SHALL start at once on success, or after the backoff delay on a handled error. Two syncs MUST never run at the same time. `neoment-sync-start` SHALL show `Synchronization started` and `neoment-sync-stop` SHALL show `Synchronization stopped`. An error while processing a response that is not contained to one event or one room SHALL be reported as a sync error, the sync token SHALL still advance to the response's `next_batch` when it is a string, and the loop SHALL continue. When processing a response is left by a non-local exit instead, such as quitting the debugger that `debug-on-error` opened, the sync token SHALL NOT change and, while the loop is still running, the next sync SHALL be scheduled after 1 s, so the loop SHALL continue.

#### Scenario: Start while running
- **WHEN** `neoment-sync-start` is called while a sync request is in flight
- **THEN** no second concurrent sync request is issued

#### Scenario: Processing error
- **WHEN** an error that is not contained to one event or one room is raised while a sync response with `next_batch` `s2` is processed
- **THEN** the error is reported as a sync error, the sync token is `s2`, and the next sync still starts

#### Scenario: Debugger quit during processing
- **WHEN** `debug-on-error` is `t`, an event of a sync response raises an error, and the user quits the debugger
- **THEN** the sync token is unchanged and a retry is scheduled after 1 s

#### Scenario: Non-local exit after the loop was stopped
- **WHEN** processing a sync response is left by a non-local exit after `neoment-sync-stop` was called
- **THEN** no further sync is scheduled

### Requirement: Sync error retries
For up to 3 consecutive errors, the client SHALL show `Error syncing: <error>\nRetrying...`. After that it SHALL show only `Error syncing: <error>`. Each error SHALL be retried after the backoff delay. An expired session SHALL stop the loop.

#### Scenario: Fourth consecutive error
- **WHEN** the fourth consecutive sync error occurs
- **THEN** the message is `Error syncing: <error>` without `Retrying...`

## ADDED Requirements

### Requirement: Sync error backoff
After the n-th consecutive sync error, the client SHALL retry after 2^(n-1) s, capped at 60 s: 1 s, 2 s, 4 s, 8 s, 16 s, 32 s, then 60 s. Any sync error, including a failure to process a response, SHALL count toward the backoff. A successful sync, `neoment-sync-start` and `neoment-sync-stop` SHALL reset the count, so the next error waits 1 s. The retry after a non-local exit out of processing SHALL wait 1 s and SHALL NOT count as an error or reset the count.

#### Scenario: Delay doubles with each consecutive error
- **WHEN** four consecutive sync requests fail
- **THEN** the retries are scheduled after 1 s, 2 s, 4 s and 8 s

#### Scenario: Delay is capped
- **WHEN** the ninth consecutive sync error occurs
- **THEN** the retry is scheduled after 60 s

#### Scenario: Processing failure counts toward the backoff
- **WHEN** a sync request fails, and processing the response of the next one raises an error that is not contained to one event or one room
- **THEN** that processing failure is the second consecutive error and is retried after 2 s

#### Scenario: Success resets the backoff
- **WHEN** three sync requests fail, the next one succeeds, and the one after fails
- **THEN** the retry after that last error is scheduled after 1 s, and its message ends with `Retrying...`

#### Scenario: Start resets the backoff
- **WHEN** five consecutive sync requests have failed and `neoment-sync-start` is called, and the sync it sends fails
- **THEN** the retry is scheduled after 1 s

#### Scenario: Non-local exit after errors
- **WHEN** two consecutive sync requests have failed and processing the next response is left by a non-local exit while the loop is running
- **THEN** the retry is scheduled after 1 s and the next sync error is still the third consecutive one, retried after 4 s
