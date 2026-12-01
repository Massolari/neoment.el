## ADDED Requirements

### Requirement: Relations without a target id are ignored
An `m.room.redaction` whose target id (top-level `redacts`, otherwise `content.redacts`) is missing or is not a non-empty string SHALL be ignored. The same SHALL hold for an `m.replace` edit or an `m.annotation` reaction whose `m.relates_to.event_id` is missing or is not a non-empty string. An ignored relation MUST NOT be added to `pending_events`, MUST NOT change any message, cached reply quote or notification candidate, and the room SHALL NOT be marked as changed.

#### Scenario: Redaction without redacts in a tracked room
- **WHEN** a tracked room receives an `m.room.redaction` with no top-level `redacts` and no `content.redacts`
- **THEN** `pending_events` stays empty, no message changes, and the room is not marked as changed

#### Scenario: Redaction with a non-string redacts
- **WHEN** a tracked room receives an `m.room.redaction` whose `content.redacts` is a number
- **THEN** no error is signaled, `pending_events` stays empty, and the room is not marked as changed

#### Scenario: Top-level redacts still wins
- **WHEN** a tracked room has message `$m` and receives an `m.room.redaction` with top-level `redacts` `$m` and no `content.redacts`
- **THEN** `$m` shows `[Redacted]` and has `was_redacted` set

#### Scenario: Edit without a target id
- **WHEN** a tracked room receives an `m.replace` edit whose `m.relates_to` has no `event_id`
- **THEN** `pending_events` stays empty and the room is not marked as changed

#### Scenario: Reaction without a target id
- **WHEN** a tracked room receives an `m.annotation` reaction whose `m.relates_to` has no `event_id`
- **THEN** `pending_events` stays empty and the room is not marked as changed
