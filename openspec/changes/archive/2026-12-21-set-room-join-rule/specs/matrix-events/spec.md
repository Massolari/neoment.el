# Spec Delta

## ADDED Requirements

### Requirement: Join rules state
The client SHALL keep a joined room's join rules from its latest `m.room.join_rules` event with state key `""`, from sync state blocks and timelines: the `join_rule` string, and the `room_id` strings of the `allow` entries whose `type` is `m.room_membership`. Events from paginated history, other state keys, and a missing or non-string `join_rule` SHALL change nothing. The event adds no timeline message.

#### Scenario: Join rule from sync
- **WHEN** a sync delivers `m.room.join_rules` with content `{"join_rule":"invite"}` for a joined room
- **THEN** the room's join rule is `invite` with no allowed spaces

#### Scenario: Restricted join rule
- **WHEN** a sync delivers `m.room.join_rules` with `{"join_rule":"restricted","allow":[{"type":"m.room_membership","room_id":"!space:s"},{"type":"org.example.other"}]}`
- **THEN** the room's join rule is `restricted` and its allowed spaces are `!space:s` only

#### Scenario: History does not replace the join rule
- **WHEN** a room's join rule is `public` and a history page delivers an older `m.room.join_rules` with `{"join_rule":"invite"}`
- **THEN** the room's join rule is still `public`

#### Scenario: Join rule without a string
- **WHEN** a room's join rule is `invite` and a sync delivers `m.room.join_rules` with `{"join_rule":5}`
- **THEN** the room's join rule is still `invite`

### Requirement: Room version
An `m.room.create` event with state key `""` SHALL set the room version to the `room_version` string of its content, or to `1` when `room_version` is missing, as the Matrix specification defines. Events from paginated history change nothing.

#### Scenario: Create event sets the room version
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"10"}`
- **THEN** the room version is `10`

#### Scenario: Create event without a version
- **WHEN** a sync delivers `m.room.create` with content `{"creator":"@a:s"}`
- **THEN** the room version is `1`

#### Scenario: Room version from history ignored
- **WHEN** a room has version `10` and a history page delivers `m.room.create` with `{"room_version":"6"}`
- **THEN** the room version is still `10`
