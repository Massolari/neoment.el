# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, the `Room version:`, `Access:`, `History:`, `Guests:` and `My name here:` lines (see their requirements); `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:`, then the addresses (joined) or `Aliases:` (invite); for a joined room, the Permissions section; and the members header.

#### Scenario: Favourite room
- **WHEN** the room is a favourite
- **THEN** the Favorite status renders as an active bubble with its `[a] toggle` hint, and the inactive statuses render in the comment face

#### Scenario: Invited room status
- **WHEN** the room is an invite
- **THEN** the Direct Message status line is omitted

#### Scenario: Aliases
- **WHEN** the room is an invite with alias `#dev:s`
- **THEN** the Links section lists `  - #dev:s` under `Aliases:`

#### Scenario: Avatar line of a joined room
- **WHEN** a joined room has an `mxc://` avatar
- **THEN** the avatar line reads `Room avatar [o] open [O] set [C] paste [D] remove`

#### Scenario: Joined room without avatar
- **WHEN** a joined room has no avatar
- **THEN** the avatar line reads `No image [O] set [C] paste`

#### Scenario: Joined room with an avatar that is not mxc
- **WHEN** a joined room's avatar is `https://example.org/a.png`
- **THEN** the avatar line reads `Unsupported avatar [O] set [C] paste [D] remove`

#### Scenario: Avatar downloaded after it changed
- **WHEN** the avatar download for the room info buffer finishes after the room's avatar was set to another URL or removed
- **THEN** the downloaded image is not shown

#### Scenario: Avatar line of an invite
- **WHEN** the room is an invite with an `mxc://` avatar
- **THEN** the avatar line reads `Room avatar [o] open with attachment handler`

#### Scenario: Access line of an invite
- **WHEN** the room is an invite
- **THEN** no `Access:` line is shown

#### Scenario: My name line of a joined room
- **WHEN** the room is joined
- **THEN** the `My name here:` line follows the `Guests:` line

#### Scenario: My name line of an invite
- **WHEN** the room is an invite
- **THEN** no `My name here:` line is shown

#### Scenario: Room version line of a joined room
- **WHEN** the room is joined
- **THEN** the `Room version:` line follows the `Room Type:` line and precedes the `Access:` line

## ADDED Requirements

### Requirement: Room version line
The `Room version:` line of a joined room SHALL show the room's version, followed by ` (unstable)` when the server's capabilities list that version as `unstable`, then, when the upgrade is offered, the hint of the Upgrade hint requirement. The version SHALL read `Unknown` while it is not known. Without known capabilities, or when they do not list the version, no mark is shown.

#### Scenario: Stable version
- **GIVEN** the joined room has version `10`, the capabilities list `10` as `stable`, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line right after `Room Type: Room` reads `Room version: 10 [^] upgrade`

#### Scenario: Unstable version
- **GIVEN** the joined room has version `1`, the capabilities list `1` as `unstable`, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 1 (unstable) [^] upgrade`

#### Scenario: Capabilities not known
- **GIVEN** the joined room has version `1`, the capabilities have not been read, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 1 [^] upgrade`

#### Scenario: Unknown version
- **GIVEN** the joined room's version is not known and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: Unknown [^] upgrade`

#### Scenario: Version of an invite
- **WHEN** the room is an invite
- **THEN** no `Room version:` line is shown

### Requirement: Upgrade hint
The `Room version:` line SHALL end with the hint ` [^] upgrade`, in the comment face, only when the upgrade is offered: the room has no tombstone and the user may send the state event `m.room.tombstone` under the send permission rule of `room-permissions` (unknown power levels allow it). Otherwise the line ends after the version and its mark.

#### Scenario: Level too low to upgrade
- **GIVEN** the joined room has version `10`, its power levels have `events` `{"m.room.tombstone": 100}` and the user has level 50
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 10`

#### Scenario: Unstable version without the level to upgrade
- **GIVEN** the joined room has version `1`, the capabilities list `1` as `unstable`, and the user may not send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 1 (unstable)`

#### Scenario: Tombstoned room
- **GIVEN** the joined room has version `10`, is tombstoned, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 10`

### Requirement: Room version and capabilities fetched on open
Opening the room info of a joined room whose version is unknown SHALL fetch its `m.room.create` state event and re-render once the version is recorded. Opening the room info of a joined room SHALL read the capabilities when they have not been read in this session, and re-render once they arrive. Failures SHALL be silent.

#### Scenario: Unknown version fetched
- **GIVEN** the joined room's version is unknown and the user may send `m.room.tombstone`
- **WHEN** the user opens its room info and the server answers the `m.room.create` request with `{"room_version": "11"}`
- **THEN** the buffer re-renders with `Room version: 11 [^] upgrade`

#### Scenario: Capabilities read once
- **GIVEN** the capabilities were read when another room info buffer opened
- **WHEN** the user opens the room info of a joined room
- **THEN** no capabilities request is sent

### Requirement: Upgrade key
In the room info buffer, `^` SHALL upgrade the room, following `room-upgrades` Upgrade a room, from any line of the buffer. The key is bound whether or not the hint is shown; when the upgrade is not offered, the command refuses with its message (`room-upgrades` Upgrade permission, Room already upgraded).

#### Scenario: Upgrade from the Room ID line
- **WHEN** the user presses `^` on the `Room ID:` line of the room info buffer of a joined room they may upgrade
- **THEN** the capabilities are read and `Upgrade <room> to version: ` is read with `completing-read`

#### Scenario: Upgrade key without the hint
- **GIVEN** the joined room is tombstoned, so its `Room version:` line has no hint
- **WHEN** the user presses `^` in its room info buffer
- **THEN** `This room has already been upgraded` is shown and no request is sent
