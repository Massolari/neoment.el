# Spec Delta

## MODIFIED Requirements

### Requirement: Single continuous loop
After a sync finishes (success or handled error), the next one SHALL start right away until sync is stopped. Two syncs MUST never run at the same time. `neoment-sync-start` SHALL show `Synchronization started` and `neoment-sync-stop` SHALL show `Synchronization stopped`. An error while processing a response that is not contained to one event or one room SHALL be reported as a sync error, the sync token SHALL still advance to the response's `next_batch` when it is a string, and the loop SHALL continue. When processing a response is left by a non-local exit instead, such as quitting the debugger that `debug-on-error` opened, the sync token SHALL NOT change and, while the loop is still running, the next sync SHALL be scheduled after the error retry delay, so the loop SHALL continue.

#### Scenario: Start while running
- **WHEN** `neoment-sync-start` is called while a sync request is in flight
- **THEN** no second concurrent sync request is issued

#### Scenario: Processing error
- **WHEN** an error that is not contained to one event or one room is raised while a sync response with `next_batch` `s2` is processed
- **THEN** the error is reported as a sync error, the sync token is `s2`, and the next sync still starts

#### Scenario: Debugger quit during processing
- **WHEN** `debug-on-error` is `t`, an event of a sync response raises an error, and the user quits the debugger
- **THEN** the sync token is unchanged and a retry is scheduled after the error retry delay

#### Scenario: Non-local exit after the loop was stopped
- **WHEN** processing a sync response is left by a non-local exit after `neoment-sync-stop` was called
- **THEN** no further sync is scheduled

## ADDED Requirements

### Requirement: Failing events are skipped during sync
When one event of a sync response raises an error while it is applied, the client SHALL skip that event and still apply the other events of the response, in every event list (room account data, state, timeline, ephemeral, invite state, global account data, presence). The sync SHALL count as successful and its token SHALL advance.

#### Scenario: Bad timeline event among good ones
- **WHEN** a joined room's timeline has a valid message `A`, an event that raises an error, and a valid message `B`, with `next_batch` `s2`
- **THEN** `A` and `B` are in the room's timeline, no sync error is reported, the sync token is `s2`, and the next sync starts right away

#### Scenario: Non-object entry in an events array
- **WHEN** a joined room's timeline `events` array holds the number `42` and a valid message
- **THEN** the valid message is applied and the sync is successful

#### Scenario: Bad global account data event
- **WHEN** a global `account_data` event raises an error and a later `m.push_rules` event in the same list is valid
- **THEN** the push rules are replaced

### Requirement: Failing rooms are isolated during sync
When processing one room of `rooms.invite`, `rooms.join` or `rooms.leave` raises an error outside its events, the client SHALL skip the rest of that room and still process the other rooms and the remaining sections of the response. A joined room that failed SHALL still count as changed.

#### Scenario: One room fails, another applies
- **WHEN** a sync joins room `!bad:s`, whose processing raises an error outside its events, and room `!good:s` with a new message
- **THEN** `!good:s` has the message, `!bad:s` is in the changed rooms, and no sync error is reported

### Requirement: Skipped work is reported once per sync
When a sync skips events or rooms, the client SHALL show one `warn` message for that sync: `Skipped <n> event(s) that failed to process: <first error>`, where the first error names the room and, when known, the event id. A sync that skips nothing SHALL show no such message. Skips collected before an error aborts the processing SHALL still be reported, along with the sync error.

#### Scenario: Two bad events in one sync
- **WHEN** one sync response has two events that raise errors
- **THEN** exactly one `warn` message starting with `[Neoment] Skipped 2 event(s) that failed to process: ` is shown

#### Scenario: Skips before a top-level error
- **WHEN** one event of a sync response raises an error and later the processing raises an error that is not contained to one event or one room
- **THEN** one `warn` message `[Neoment] Skipped 1 event(s) that failed to process: ...` and the sync error are both shown

### Requirement: Errors reach the debugger when debugging
When `debug-on-error` is non-nil, an error raised while an event or room is processed SHALL enter the debugger before the per-event or per-room isolation handles it, so the debugger can show it. If the debugger returns, the isolation still catches the error.

#### Scenario: Debugging a bad event
- **WHEN** `debug-on-error` is `t` and a timeline event raises an error during a sync
- **THEN** the debugger is entered with the error before the per-event isolation handles it
- **AND** if the debugger is quit, the event is not skipped
