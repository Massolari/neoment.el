# room-upgrades Specification

## Purpose

Lets the user follow a Matrix room upgrade in both directions with the keyboard alone: from a tombstoned room to its replacement, and from an upgraded room back to the room it replaced.

## Requirements

### Requirement: Go to the replacement room
In a room or thread buffer of a tombstoned room whose tombstone names a replacement room, `RET` on any tombstone notice line and the command `neoment-room-goto-replacement` (key `]`, anywhere in the buffer) SHALL go to the replacement room. Going to a room is defined by "Going to an upgrade room".

#### Scenario: RET on the notice opens a joined replacement
- **GIVEN** `!old:s` is tombstoned with replacement `!new:s` and the user is a member of `!new:s`
- **WHEN** the user presses `RET` on the `New room: !new:s` line of the `!old:s` buffer
- **THEN** the `!new:s` room buffer opens in that window and no join request is sent

#### Scenario: Command from anywhere in the buffer
- **GIVEN** `!old:s` is tombstoned with replacement `!new:s` and point is on a message
- **WHEN** the user presses `]`
- **THEN** Neoment goes to `!new:s` the same way `RET` on the notice does

#### Scenario: RET elsewhere still composes
- **GIVEN** `!old:s` is tombstoned
- **WHEN** the user presses `RET` on a message line
- **THEN** `neoment-room-compose` runs as before

### Requirement: Going to the replacement room without a target
When the room has no tombstone, `neoment-room-goto-replacement` SHALL show `This room has not been upgraded`. When the tombstone names no replacement room, the command SHALL show `This room's upgrade names no new room`, and `RET` on its notice SHALL behave as elsewhere in the buffer.

#### Scenario: Room not upgraded
- **WHEN** the user presses `]` in a room with no tombstone
- **THEN** `This room has not been upgraded` is shown and no request is sent

#### Scenario: Tombstone without replacement
- **WHEN** the user presses `]` in a room whose tombstone has no replacement room
- **THEN** `This room's upgrade names no new room` is shown and no request is sent

### Requirement: Going to an upgrade room
Going to an upgrade room SHALL open it when the user is a member. Otherwise the client SHALL show `Joining <room>...`, send a join through the via servers, and open the room on success. A `M_FORBIDDEN` join SHALL offer a knock through those servers, as `neoment-join` does. Any other error SHALL show `Failed to join room <room>: <error>`. A minibuffer that is busy when the join completes SHALL NOT be interrupted.

#### Scenario: Join the replacement room
- **GIVEN** `!old:s` is tombstoned with replacement `!new:t` and the user is not a member of `!new:t`
- **WHEN** the user presses `]` in the `!old:s` buffer
- **THEN** `POST /join/!new:t` is sent with `via` parameters, and on success the `!new:t` room buffer opens

#### Scenario: Join refused
- **GIVEN** the join of the replacement room fails with `M_FORBIDDEN` and the room does not accept knocks
- **WHEN** the join completes
- **THEN** `Failed to join room !new:t: <error>` is shown

### Requirement: Via servers of an upgrade room
Joins, knocks and previews of an upgrade room SHALL go through these servers, in order and without repeats: the server part of the target room id when it has one, the server of the user who sent the tombstone or create event, and the servers of the current room's joined members other than the user's own server, most common first, at most three. The user's own server and `matrix.org` come first, as for every join.

#### Scenario: Via servers for the replacement room
- **GIVEN** `!old:s` has joined members `@a:x`, `@b:x`, `@c:y` and `@d:z`, and its tombstone was sent by `@admin:s` with replacement `!new:t`
- **WHEN** the user goes to the replacement room
- **THEN** the join's `via` parameters hold `t`, `s`, `x`, then `y` and `z` (most common first, with ties in either order), after the user's server and `matrix.org`

#### Scenario: Members on the user's own server
- **GIVEN** the user is on server `s`, and most members of `!old:s` are on `s`, the others on `x`, `y`, `z` and `w`
- **WHEN** the user goes to the replacement room
- **THEN** the three member servers in the `via` parameters are taken from `x`, `y`, `z` and `w`, and `s` takes none of the three places

#### Scenario: Room id without a server part
- **GIVEN** the replacement room id has no `:server` part (room version 12)
- **WHEN** the user goes to the replacement room
- **THEN** the `via` parameters start with the tombstone sender's server, after the user's server and `matrix.org`

### Requirement: Go to the predecessor room
In a room buffer of a room that has a predecessor, `RET` on the predecessor line and the command `neoment-room-goto-predecessor` (key `[`, anywhere in the buffer) SHALL go to the predecessor room. When the user is a member of it, it SHALL open. Otherwise the client SHALL ask `You are not in the old room` with the choices Join, Preview and Cancel. Join goes to the room as "Going to an upgrade room" says, and Preview previews it, both through the via servers.

#### Scenario: Open a joined predecessor
- **GIVEN** `!new:s` has predecessor `!old:s` and the user is a member of `!old:s`
- **WHEN** the user presses `RET` on the predecessor line of the `!new:s` buffer
- **THEN** the `!old:s` room buffer opens in that window

#### Scenario: Preview a predecessor the user left
- **GIVEN** `!new:s` has predecessor `!old:s` and the user is not a member of `!old:s`
- **WHEN** the user presses `[` and chooses Preview
- **THEN** `!old:s` is previewed through the via servers and no join request is sent

#### Scenario: Cancel
- **GIVEN** the user is not a member of the predecessor room
- **WHEN** the user presses `[` and chooses Cancel
- **THEN** nothing is sent and the buffer stays as it was

### Requirement: Going to the predecessor without one
When the room has no known predecessor, `neoment-room-goto-predecessor` SHALL show `This room does not continue an older room`.

#### Scenario: No predecessor
- **WHEN** the user presses `[` in a room whose create event has no `predecessor`
- **THEN** `This room does not continue an older room` is shown and no request is sent

### Requirement: Upgrade commands in the room menu
`neoment-room-menu` SHALL offer `]` "Go to new room" and `[` "Go to old room" in its Room group. Each SHALL be inapt when its command would have no target.

#### Scenario: Menu in an upgraded room
- **GIVEN** the room is tombstoned with a replacement and has no predecessor
- **WHEN** the user opens `neoment-room-menu`
- **THEN** `]` is available and `[` is greyed out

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
