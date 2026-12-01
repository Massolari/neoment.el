## ADDED Requirements

### Requirement: Untracked rooms remember recent event ids
An untracked room keeps no raw events, so to ignore duplicates it SHALL remember the ids of the 256 most recent events it handled, dropping the oldest first. That memory SHALL be cleared when the room starts being tracked, so history loaded on open is not ignored. When the room stops being tracked, it SHALL start with the ids of the newest events (by `origin_server_ts`) handled while tracked.

#### Scenario: Duplicate event in an untracked room
- **WHEN** an untracked room whose kept message is `$last` receives the reaction `$r` to `$last` in two syncs
- **THEN** `$last` lists `$r` once, and the second delivery does not mark the room as changed

#### Scenario: Untracked room forgets old ids
- **WHEN** an untracked room handled more than 256 events after `$e`
- **THEN** it no longer needs to remember `$e`, and memory per room stays bounded

#### Scenario: Message re-delivered after the buffer is closed
- **WHEN** the message `$m` was handled while the buffer was open, the buffer is closed, and `$m` is delivered again
- **THEN** the second delivery is ignored: it does not mark the room as changed and does not add `$m` as a notification candidate again

#### Scenario: Opening a buffer does not ignore history
- **WHEN** an untracked room handled the event `$e`, and the buffer is then opened and history delivers `$e`
- **THEN** `$e` is processed and shown in the room

## MODIFIED Requirements

### Requirement: Reactions
`m.reaction` with `m.annotation` SHALL add `{event_id, sender}` under `reactions[key]` of the target message. If the target is unknown, the reaction SHALL become pending in a tracked room and be dropped in an untracked room (see Untracked rooms keep no pending events). A reaction whose `event_id` is already listed under that key SHALL NOT be added again, and the room SHALL NOT be marked as changed.

#### Scenario: Two users react
- **WHEN** two users react 👍 to a message
- **THEN** `reactions["👍"]` has two entries

#### Scenario: Reaction re-delivered after the buffer is closed
- **WHEN** the reaction `$r` to the last message `$last` was applied while the buffer was open, the buffer is closed, and `$r` is delivered again
- **THEN** `reactions` of `$last` still lists `$r` once
