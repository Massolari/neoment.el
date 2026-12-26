# Spec Delta

## MODIFIED Requirements

### Requirement: Continuous sync loop
Until stopped, the next sync SHALL start at once on success, after the wait described in "Wait for the encryption helper" when it applies, or after the backoff delay on a handled error. Two syncs MUST never run at the same time. `neoment-sync-start` SHALL show `Synchronization started` and `neoment-sync-stop` SHALL show `Synchronization stopped`.

#### Scenario: Start while running
- **WHEN** `neoment-sync-start` is called while a sync request is in flight
- **THEN** no second concurrent sync request is issued

#### Scenario: Start while waiting
- **WHEN** `neoment-sync-start` is called while the next sync request waits for the encryption helper
- **THEN** one sync request is sent after the wait

### Requirement: Processing order
A sync response SHALL be processed in this order: clear notification candidates, give the crypto sections to the encryption helper when one is used, `rooms.knock`, `rooms.invite`, `rooms.join`, `rooms.leave`, global `account_data`, `presence`, clear notification candidates again. Afterwards the room list (if open) SHALL refresh, and so SHALL every open room buffer whose room changed. Processing the rooms SHALL NOT wait for the helper's answer.

#### Scenario: Open room changed
- **WHEN** a sync brings a new message for a room whose buffer is open
- **THEN** that room buffer is re-rendered and buffers of unchanged rooms are not

#### Scenario: Knock processed before the other sections
- **WHEN** a sync response has rooms in `rooms.knock` and `rooms.join`
- **THEN** the knocked rooms are recorded before the joined rooms are processed

#### Scenario: Crypto sections first
- **WHEN** a sync response has `to_device` events and rooms, and a helper is ready
- **THEN** the helper is sent the events before any room is processed, and the rooms are shown without waiting for its answer

## ADDED Requirements

### Requirement: Wait for the encryption helper
The next sync request SHALL be sent only after the helper stored the crypto sections of every earlier response. The wait SHALL end after 10 seconds, and at once when encryption is turned off. After a wait that ended without the answer, sync SHALL NOT wait again until the helper stored everything. Without a helper there SHALL be no wait.

#### Scenario: Acknowledged
- **WHEN** the helper answers 50 ms after a sync response was processed
- **THEN** the next sync request is sent after that answer, not before

#### Scenario: No helper
- **WHEN** no helper is installed, or encryption is off
- **THEN** the next sync request is sent at once

#### Scenario: Helper never answers
- **WHEN** the helper does not answer
- **THEN** the next sync request is sent 10 seconds after the first wait began, and later ones without waiting

#### Scenario: Helper dies
- **WHEN** the helper exits before it answers and is ready again 2 seconds later
- **THEN** it is sent the same crypto sections again, and the next sync request follows its answer

#### Scenario: Sync stopped during the wait
- **WHEN** the user stops sync, logs out or quits during the wait
- **THEN** no sync request is sent when the wait ends

### Requirement: Sync loop ends with its session
When the session is replaced or ends, its sync loop SHALL end, together with a request in flight, a wait for the encryption helper or a scheduled retry. It SHALL NOT hold back the loop of another session, and that loop SHALL start only when its login or restore completes.

#### Scenario: Account changed during a request
- **WHEN** the session of `@a:s` is replaced by a login as `@b:s` while a sync request of `@a:s` is in flight
- **THEN** the first sync request of `@b:s` is sent once that login completes, and a late answer to `@a:s` changes nothing

#### Scenario: Session ends while a response is processed
- **WHEN** the client is replaced while the crypto sections of a response are written to the helper
- **THEN** the rest of the response is dropped, and the new client gets neither its rooms nor its token

#### Scenario: Client replaced without a login
- **WHEN** the client is reset during a sync request and nobody logs in
- **THEN** no further sync request is sent

#### Scenario: Account changed during the wait
- **WHEN** another account logs in during the wait
- **THEN** its sync starts and nothing of the first account is given to its helper
