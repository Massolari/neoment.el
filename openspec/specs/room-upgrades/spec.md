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
