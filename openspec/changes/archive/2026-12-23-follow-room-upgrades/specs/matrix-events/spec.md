# Spec Delta

## MODIFIED Requirements

### Requirement: Room account data and state events
The client SHALL apply:
- `m.fully_read` → `fully_read`
- `m.marked_unread` → `unread` (see Marked unread flag)
- `m.tag` → favourite / lowpriority
- `m.room.name` → name (the explicit name; a missing or empty `name` clears it, leaving the room unnamed)
- `m.room.topic` → topic
- `m.room.avatar` → `avatar_url`
- `m.room.tombstone` → `{body or "This room has been upgraded", replacement_room, sender}`
- `m.space.child` → `space_rooms` (see Space children)
- `m.typing` → `typing = user_ids`

#### Scenario: Tombstone without body
- **WHEN** an `m.room.tombstone` has no `body`
- **THEN** the tombstone body is `This room has been upgraded`

#### Scenario: Tombstone records its sender
- **WHEN** `@admin:s` sends an `m.room.tombstone` with `replacement_room` `!new:s`
- **THEN** the tombstone's replacement room is `!new:s` and its sender is `@admin:s`

#### Scenario: Empty name falls back to the alias
- **WHEN** a room with name `dev` and aliases `#dev:s` receives an `m.room.name` with an empty `name`
- **THEN** the room has no explicit name and its display name is `#dev:s`

## ADDED Requirements

### Requirement: Tombstone replacement room must be a string
An `m.room.tombstone` `replacement_room` SHALL be used only when it is a non-empty string; any other value SHALL count as no replacement room.

#### Scenario: Non-string replacement room
- **WHEN** an `m.room.tombstone` has `replacement_room` `5`
- **THEN** the tombstone has no replacement room, and rendering the room signals no error

### Requirement: Room predecessor
An `m.room.create` event with state key `""` SHALL set the room's predecessor from `predecessor` in its content: the `room_id` string, the `event_id` string when there is one, and the create event's sender. When `predecessor` is missing, is not an object, or has no non-empty `room_id` string, the room has no predecessor. A fetched create event SHALL set it the same way. Events from paginated history change nothing.

#### Scenario: Create event with a predecessor
- **WHEN** a sync delivers `m.room.create` from `@admin:s` with content `{"room_version":"10","predecessor":{"room_id":"!old:s","event_id":"$tomb"}}`
- **THEN** the room's predecessor is room `!old:s`, event `$tomb`, sender `@admin:s`

#### Scenario: Predecessor without event id
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"12","predecessor":{"room_id":"!old"}}`
- **THEN** the room's predecessor is room `!old` with no event id

#### Scenario: No predecessor
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"10"}`
- **THEN** the room has no predecessor

#### Scenario: Malformed predecessor
- **WHEN** a sync delivers `m.room.create` with content `{"predecessor":"!old:s"}`
- **THEN** the room has no predecessor and no error is signalled

#### Scenario: Predecessor from history ignored
- **WHEN** a history page delivers `m.room.create` with a `predecessor` for a room with no predecessor
- **THEN** the room still has no predecessor

#### Scenario: Fetched create event
- **GIVEN** a room whose creators are unknown is opened
- **WHEN** the fetched `m.room.create` has a `predecessor` with `room_id` `!old:s`
- **THEN** the room's predecessor is `!old:s` and its room buffers re-render
