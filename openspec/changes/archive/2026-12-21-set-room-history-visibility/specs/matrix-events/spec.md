# Spec Delta

## ADDED Requirements

### Requirement: Room history visibility
Each joined room SHALL keep its history visibility: unknown until seen, else the `history_visibility` string of the room's `m.room.history_visibility` event with state key `""`. A missing, empty or non-string value SHALL count as `shared`, the Matrix default. Events from sync timelines and state blocks and from a state refresh SHALL set it; events from paginated history SHALL NOT. The event SHALL add no timeline message.

#### Scenario: Visibility from a sync
- **WHEN** a sync delivers an `m.room.history_visibility` with `history_visibility` `joined` for `!r:s`
- **THEN** the history visibility of `!r:s` is `joined`

#### Scenario: Visibility in a history page
- **WHEN** the room's history visibility is `joined` and a history page `chunk` delivers an older `m.room.history_visibility` with `shared`
- **THEN** the history visibility is still `joined`

#### Scenario: Missing value
- **WHEN** a sync delivers an `m.room.history_visibility` with empty content
- **THEN** the history visibility is `shared`

#### Scenario: Value unknown to the client
- **WHEN** a sync delivers an `m.room.history_visibility` with `history_visibility` `org.example.custom`
- **THEN** the history visibility is `org.example.custom`

#### Scenario: Unknown until seen
- **WHEN** a room was joined and no `m.room.history_visibility` event was seen
- **THEN** its history visibility is unknown
