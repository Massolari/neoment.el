# Spec Delta

## MODIFIED Requirements

### Requirement: Room tracking
A room SHALL be tracked while its room buffer or a thread buffer of it is open. An untracked room keeps only its last non-state message and drops events. Opening a buffer SHALL start tracking, clear messages and reload history. Closing the last such buffer SHALL stop tracking, keep only the last message, and clear `events`, `pending_events` and `prev_batch`. The kept message SHALL stay stored under its effective id, so relations that target it still apply after the buffer is closed.

#### Scenario: Untracked room receives messages
- **WHEN** an untracked room receives 3 messages in one sync
- **THEN** only the newest non-state message is kept

#### Scenario: Closing a buffer keeps an edited message under its original id
- **WHEN** the last message `$o` was edited by `$oe` and the room buffer is closed
- **THEN** the only kept message is stored under `$o`, and a later reaction to `$o` is applied to it instead of going pending

#### Scenario: An open thread buffer keeps the room tracked
- **WHEN** the room buffer is closed while a thread buffer of the same room is still open
- **THEN** the room stays tracked and keeps its messages and raw events until that thread buffer is closed too
