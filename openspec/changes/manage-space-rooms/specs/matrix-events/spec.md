# Spec Delta

## MODIFIED Requirements

### Requirement: Room account data and state events
The client SHALL apply:
- `m.fully_read` → `fully_read`
- `m.marked_unread` → `unread`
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

### Requirement: Space children
An `m.space.child` event SHALL add its `state_key` to the space's `space_rooms` when its content has a non-empty `via` array. Otherwise SHALL remove it: empty content, a missing or empty `via`, or a `via` that is not an array. Events from paginated history change nothing (see Paginated history keeps current state).

#### Scenario: Space child added
- **WHEN** a sync delivers `m.space.child` for `!child:s` with content `{"via":["s"]}` in space `!sp:s`
- **THEN** `!child:s` is in the `space_rooms` of `!sp:s`

#### Scenario: Space child removed
- **WHEN** `!child:s` is in the `space_rooms` of `!sp:s` and a sync delivers `m.space.child` for `!child:s` with content `{}`
- **THEN** `!child:s` is no longer in the `space_rooms` of `!sp:s`, and the room list no longer shows it under `!sp:s`

#### Scenario: Space child without via
- **WHEN** `!child:s` is in the `space_rooms` of `!sp:s` and a sync delivers `m.space.child` for `!child:s` with content `{"suggested":true}`
- **THEN** `!child:s` is no longer in the `space_rooms` of `!sp:s`

#### Scenario: Removal in history ignored
- **WHEN** `!child:s` is in the `space_rooms` of `!sp:s` and a history page delivers `m.space.child` for `!child:s` with content `{}`
- **THEN** `!child:s` is still in the `space_rooms` of `!sp:s`

### Requirement: Room type
An `m.room.create` event with state key `""` SHALL set the room type to the `type` string of its content, or to none when `type` is missing or not a string. Events from paginated history change nothing.

#### Scenario: Create event sets the room type
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"10","type":"m.space"}`
- **THEN** the room type is `m.space`

#### Scenario: Room type from history ignored
- **WHEN** a history page delivers `m.room.create` with content `{"type":"m.space"}` for a room with no type
- **THEN** the room still has no type
