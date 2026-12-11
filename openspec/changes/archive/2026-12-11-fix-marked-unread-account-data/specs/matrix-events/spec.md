## MODIFIED Requirements

### Requirement: Room account data and state events
The client SHALL apply:
- `m.fully_read` → `fully_read`
- `m.marked_unread` → `unread` (see Marked unread flag)
- `m.tag` → favourite / lowpriority
- `m.room.name` → name (the explicit name; a missing or empty `name` clears it, leaving the room unnamed)
- `m.room.topic` → topic
- `m.room.avatar` → `avatar_url`
- `m.room.tombstone` → `{body or "This room has been upgraded", replacement_room}`
- `m.space.child` → `space_rooms` (see Space children)
- `m.typing` → `typing = user_ids`

#### Scenario: Tombstone without body
- **WHEN** an `m.room.tombstone` has no `body`
- **THEN** the tombstone body is `This room has been upgraded`

#### Scenario: Empty name falls back to the alias
- **WHEN** a room with name `dev` and aliases `#dev:s` receives an `m.room.name` with an empty `name`
- **THEN** the room has no explicit name and its display name is `#dev:s`

## ADDED Requirements

### Requirement: Marked unread flag
The room's `unread` flag SHALL be set from `m.marked_unread` or the unstable `com.famedly.marked_unread` in the room's `account_data`: true when `content.unread` is `true`, false otherwise. When one account data batch holds both types, `m.marked_unread` SHALL win. Either type arriving in a room's timeline or state SHALL NOT change the flag.

#### Scenario: Stable type sets the flag
- **WHEN** a sync's room `account_data` holds `m.marked_unread` with `{"unread": true}`
- **THEN** the room is marked unread

#### Scenario: Unstable type sets the flag
- **WHEN** a sync's room `account_data` holds only `com.famedly.marked_unread` with `{"unread": true}`
- **THEN** the room is marked unread

#### Scenario: Stable type wins
- **WHEN** one sync's room `account_data` holds `com.famedly.marked_unread` with `{"unread": true}` and `m.marked_unread` with `{"unread": false}`, in either order
- **THEN** the room is not marked unread

#### Scenario: Timeline event is ignored
- **WHEN** another member's `m.marked_unread` event with `{"unread": true}` arrives in the room's timeline
- **THEN** the user's room is not marked unread
