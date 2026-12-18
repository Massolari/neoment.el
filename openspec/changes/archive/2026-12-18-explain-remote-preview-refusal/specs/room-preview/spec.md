# Spec Delta

## MODIFIED Requirements

### Requirement: Rooms that cannot be previewed
When the summary has `world_readable` false, or `/messages` answers 403, `M_FORBIDDEN`, 404 or `M_NOT_FOUND`, no preview buffer SHALL be shown and a question SHALL be asked from the command loop, with the choices Join and Cancel, or Knock and Cancel when the room's `join_rule` is `knock`. The question SHALL say that the homeserver isn't in the room when `/messages` refused. When `world_readable` is false, `/messages` SHALL NOT be requested.

#### Scenario: Not world readable
- **WHEN** the summary of `!r:s` has `world_readable` false and `join_rule` `public`
- **THEN** no `/messages` request is sent, no preview buffer exists, and `This room can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Forbidden by the server
- **WHEN** `/messages` answers 403 `M_FORBIDDEN`
- **THEN** no preview buffer exists and `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Not found by the server
- **WHEN** `/messages` answers 404 `M_NOT_FOUND`
- **THEN** no preview buffer exists and `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages` is asked

#### Scenario: Knock room
- **WHEN** the room cannot be previewed and its `join_rule` is `knock`
- **THEN** the choices are Knock and Cancel, and Knock asks `Reason (optional): ` and knocks through the room's `via` servers

#### Scenario: Join from the question
- **WHEN** the user picks Join
- **THEN** a join request through the room's `via` servers is sent and the room opens as a normal room buffer on success

#### Scenario: Cancel
- **WHEN** the user picks Cancel
- **THEN** no request is sent
