# Spec Delta

## MODIFIED Requirements

### Requirement: Skipped work is reported once per sync
When a sync skips events or rooms, the client SHALL show one `warn` message for that sync: `Skipped <n> event(s) that failed to process: <first error>`, where the first error names the room and, when known, the event id. For an encrypted room the error SHALL be named by its kind only. A sync that skips nothing SHALL show no such message. Skips collected before an error aborts the processing SHALL still be reported, along with the sync error.

#### Scenario: Two bad events in one sync
- **WHEN** one sync response has two events that raise errors
- **THEN** exactly one `warn` message starting with `[Neoment] Skipped 2 event(s) that failed to process: ` is shown

#### Scenario: Skips before a top-level error
- **WHEN** one event of a sync response raises an error and later the processing raises an error that is not contained to one event or one room
- **THEN** one `warn` message `[Neoment] Skipped 1 event(s) that failed to process: ...` and the sync error are both shown

#### Scenario: Bad event in an encrypted room
- **WHEN** an event of an encrypted room raises an error that quotes its content
- **THEN** the message names the room, the event id and the kind of error, and not the content
