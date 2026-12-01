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

### Requirement: Invalid reply and edit target ids change nothing
A message whose `m.relates_to.m.in_reply_to.event_id` is not a non-empty string SHALL be shown without a quote: no reply quote is cached and no event is fetched for it. A redaction of a stored `m.replace` edit whose `event_id` is missing or is not a non-empty string SHALL change nothing and report no change.

#### Scenario: Reply with an invalid in_reply_to id
- **WHEN** a tracked room receives a message whose `m.in_reply_to.event_id` is a number or an empty string
- **THEN** no error is signaled, the message is shown without a quote, and no event is fetched

#### Scenario: Redaction of an edit without a valid target
- **WHEN** a tracked room has stored an `m.replace` edit whose `event_id` is missing or invalid and receives a redaction of that edit
- **THEN** the redaction reports no change and no message is reverted or redacted
