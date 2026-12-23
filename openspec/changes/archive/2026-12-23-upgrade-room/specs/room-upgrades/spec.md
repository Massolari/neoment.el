# Spec Delta

## ADDED Requirements

### Requirement: Upgrade a room
The user SHALL be able to upgrade a joined room from the keyboard alone, from any line of a room buffer or of its room info buffer. Upgrading reads the server's room versions, asks for the new version, asks for confirmation, then sends the upgrade request. In a room the user has not joined, such as an invite or a preview, it SHALL show `Only available in joined rooms` and send nothing.

#### Scenario: Upgrade from the room buffer
- **GIVEN** the user may send `m.room.tombstone` in the joined room `Dev`
- **WHEN** the user presses `M ^` in the `Dev` room buffer
- **THEN** `GET /_matrix/client/v3/capabilities` is sent, then the version prompt opens

#### Scenario: Upgrade from an invite
- **WHEN** the user presses `^` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and no request is sent

### Requirement: Upgrade permission
Upgrading SHALL be allowed only when the user may send the state event `m.room.tombstone` in the room, under the send permission rule of `room-permissions`. Otherwise it SHALL show `You need power level N to upgrade the room in <room>` and send nothing.

#### Scenario: Level too low
- **GIVEN** the power levels of `Dev` have `events` `{"m.room.tombstone": 100}` and the user has level 50
- **WHEN** the user starts the upgrade of `Dev`
- **THEN** `You need power level 100 to upgrade the room in Dev` is shown and no request is sent

#### Scenario: Tombstone level from state_default
- **GIVEN** the power levels of `Dev` have no `m.room.tombstone` entry, `state_default` 50, and the user has level 50
- **WHEN** the user starts the upgrade of `Dev`
- **THEN** the capabilities request is sent

#### Scenario: Creator of a version 12 room
- **GIVEN** the user is a creator of the version 12 room `Dev` and is not listed in its power levels
- **WHEN** the user starts the upgrade of `Dev`
- **THEN** the capabilities request is sent

### Requirement: Room already upgraded
Upgrading a room that already has a tombstone SHALL show `This room has already been upgraded` and send nothing.

#### Scenario: Tombstoned room
- **GIVEN** `!old:s` is tombstoned
- **WHEN** the user starts the upgrade of `!old:s`
- **THEN** `This room has already been upgraded` is shown and no request is sent

### Requirement: Upgrade version choice
The new version SHALL be read with `completing-read` and the prompt `Upgrade <room> to version: `, requiring a match, among the versions of `m.room_versions.available` in the capabilities. The server's `default` version SHALL come first and be the default answer; the other versions follow from the highest number down, non-numeric versions last by name. Each candidate is the version, followed by ` (default)`, ` (unstable)` and ` (current)` when they apply.

#### Scenario: Candidates and default
- **GIVEN** the capabilities have `m.room_versions` `{"default": "10", "available": {"1": "unstable", "9": "stable", "10": "stable", "11": "stable"}}` and the room has version 9
- **WHEN** the version prompt opens
- **THEN** the candidates are `10 (default)`, `11`, `9 (current)` and `1 (unstable)` in this order, and an empty answer picks `10 (default)`

#### Scenario: Non-numeric version
- **GIVEN** `available` is `{"10": "stable", "org.example.v1": "unstable"}` with default `10`
- **WHEN** the version prompt opens
- **THEN** the candidates are `10 (default)` and `org.example.v1 (unstable)`

### Requirement: Room versions missing from capabilities
When the capabilities have no `m.room_versions` or it lists no available version, upgrading SHALL show `The server does not list the room versions it supports` and send no upgrade request. When the capabilities request fails, it SHALL show `Failed to upgrade the room: <error>`.

#### Scenario: No room versions
- **WHEN** the capabilities are `{}`
- **THEN** `The server does not list the room versions it supports` is shown and no upgrade request is sent

#### Scenario: Capabilities error
- **WHEN** the capabilities request returns `500` with error `Internal error`
- **THEN** `Failed to upgrade the room: Internal error` is shown and no upgrade request is sent

### Requirement: Upgrade confirmation
After the version is chosen, the client SHALL ask with `yes-or-no-p`: `Upgrade <room> to version <v>? The room will be closed and its members will have to join the new room `. A negative answer, or quitting any prompt, SHALL send nothing.

#### Scenario: Declined
- **WHEN** the user picks `11` and answers `no`
- **THEN** no upgrade request is sent

### Requirement: Upgrade request
After confirmation, the client SHALL show `Upgrading <room>...` and send `POST /_matrix/client/v3/rooms/<room id>/upgrade` with the body `{"new_version": "<v>"}`, the room id URL-encoded.

#### Scenario: Request body
- **WHEN** the user upgrades `!r:s` to version `11` and confirms
- **THEN** `POST /_matrix/client/v3/rooms/%21r%3As/upgrade` is sent with the body `{"new_version":"11"}`

### Requirement: Upgrade result
On success the client SHALL show `Upgraded <room> to version <v>` and open the `replacement_room` of the answer next to the room list, as a space when the old room is a space; when the minibuffer is busy it SHALL NOT open it and say so. On failure it SHALL show `Not allowed to upgrade the room in <room>: <message>` for `M_FORBIDDEN` and `Failed to upgrade the room: <error>` otherwise.

#### Scenario: New room opens
- **WHEN** the upgrade of `Dev` to `11` answers `{"replacement_room": "!new:s"}`
- **THEN** `Upgraded Dev to version 11` is shown and the `!new:s` room buffer opens

#### Scenario: Unsupported version
- **WHEN** the upgrade answers `400` with errcode `M_UNSUPPORTED_ROOM_VERSION` and error `Unknown room version`
- **THEN** `Failed to upgrade the room: Unknown room version` is shown and no room opens

#### Scenario: Forbidden
- **WHEN** the upgrade of `Dev` answers `403` with errcode `M_FORBIDDEN` and error `You cannot upgrade`
- **THEN** `Not allowed to upgrade the room in Dev: You cannot upgrade` is shown

### Requirement: Upgrade entry points
Upgrading SHALL be reachable as `^` "Upgrade room" in the *Room settings* group of `neoment-room-menu`, greyed out when the room is already upgraded or the user may not send `m.room.tombstone`, and as `^` in the room info buffer, whose `Room version:` line shows the `[^] upgrade` hint under the same condition (`room-info` Upgrade hint). The upgrade is *offered* when this condition holds; the menu and room info SHALL decide it with the same check.

#### Scenario: Menu greyed out
- **GIVEN** the user may not send `m.room.tombstone` in the room
- **WHEN** the user opens `neoment-room-menu`
- **THEN** `^` "Upgrade room" is greyed out

#### Scenario: Menu in an upgraded room
- **GIVEN** the room is tombstoned
- **WHEN** the user opens `neoment-room-menu`
- **THEN** `^` "Upgrade room" is greyed out
