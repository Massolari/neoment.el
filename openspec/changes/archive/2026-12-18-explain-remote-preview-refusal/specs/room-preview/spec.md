# Spec Delta

## MODIFIED Requirements

### Requirement: Rooms that cannot be previewed
When the summary has `world_readable` false, or `/messages` answers 403, `M_FORBIDDEN`, 404 or `M_NOT_FOUND`, no preview buffer SHALL be shown and a question SHALL be asked from the command loop, with the choices Join and Cancel, or Knock and Cancel when the room's `join_rule` is `knock`. When `world_readable` is false, `/messages` SHALL NOT be requested.

#### Scenario: Not world readable
- **WHEN** the summary of `!r:s` has `world_readable` false and `join_rule` `public`
- **THEN** no `/messages` request is sent, no preview buffer exists, and `This room can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Knock room
- **WHEN** the room cannot be previewed and its `join_rule` is `knock`
- **THEN** the choices are Knock and Cancel, and Knock asks `Reason (optional): ` and knocks through the room's `via` servers

#### Scenario: Join from the question
- **WHEN** the user picks Join
- **THEN** a join request through the room's `via` servers is sent and the room opens as a normal room buffer on success

#### Scenario: Cancel
- **WHEN** the user picks Cancel
- **THEN** no request is sent

## ADDED Requirements

### Requirement: Wording of the cannot-preview question
The cannot-preview question SHALL say that the homeserver isn't in the room when `/messages` refused a room whose summary has `world_readable` true; otherwise it SHALL be `This room can't be previewed; join it to read messages`.

#### Scenario: Forbidden by the server
- **WHEN** the summary has `world_readable` true and `/messages` answers 403 `M_FORBIDDEN`
- **THEN** no preview buffer exists and `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Not found by the server
- **WHEN** the summary has `world_readable` true and `/messages` answers 404 `M_NOT_FOUND`
- **THEN** no preview buffer exists and `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages` is asked

#### Scenario: Refused without a world-readable summary
- **WHEN** the summary is unavailable or lacks `world_readable`, and `/messages` answers 403 `M_FORBIDDEN` or 404 `M_NOT_FOUND`
- **THEN** no preview buffer exists and `This room can't be previewed; join it to read messages` is asked
