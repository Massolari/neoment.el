# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, `Access: <access> [J] change`, `History: <label> [H] change` and `Guests: <label> [G] change`; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:`, then the addresses (joined) or `Aliases:` (invite); for a joined room, the Permissions section; and the members header.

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

### Requirement: Member actions with RET
`RET` on a member, invited or banned line SHALL read an action with `completing-read` (`Action for <member>: `), offering only the actions that apply to that user's membership, and run the chosen one on that user. On an address line `RET` SHALL offer the address actions (see Address actions with RET). On a permission line `RET` SHALL change that permission (see Permission lines). Off such lines `RET` SHALL show `No member on this line`.

#### Scenario: Actions of a joined member
- **WHEN** the user presses `RET` on the line of another joined member
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level` and `Copy user id`

#### Scenario: Actions of an invited user
- **WHEN** the user presses `RET` on a line of the Invited section
- **THEN** the actions are `Open direct message`, `Revoke invitation`, `Ban`, `Set power level` and `Copy user id`

#### Scenario: Actions of a banned user
- **WHEN** the user presses `RET` on a line of the Banned section
- **THEN** the actions are `Unban` and `Copy user id`

#### Scenario: Own line
- **WHEN** the user presses `RET` on their own member line
- **THEN** the actions are `Set power level` and `Copy user id`

#### Scenario: Not a member line
- **WHEN** the user presses `RET` on the `Room ID:` line
- **THEN** `No member on this line` is shown

#### Scenario: Open a direct message
- **WHEN** the user presses `RET` on the line of `@b:s` and picks `Open direct message`
- **THEN** the existing direct message with `@b:s` opens, or one is created, as with joining a user id

#### Scenario: Copy the user id
- **WHEN** the user picks `Copy user id` on the line of `@b:s`
- **THEN** `@b:s` is added to the kill ring and `Copied @b:s` is shown

## ADDED Requirements

### Requirement: Permissions section
The room info buffer of a joined room SHALL show, between the Links section and the members header, `── Permissions ──`, a hint line `[RET] change [S] change a permission [!] toggle read-only`, then one line `<permission>: <level label>` per permission, in the order of the room permissions list. With unknown power levels the section SHALL show `Permissions unknown` instead of the permission lines.

#### Scenario: Default power levels
- **WHEN** a joined room has power levels `{users_default: 0, events_default: 0}`
- **THEN** the section lists `Send messages: Default (0)`, `Kick users: Moderator (50)` and `Notify everyone (@room): Moderator (50)`

#### Scenario: Read-only room
- **WHEN** the room's power levels have `events_default` 50 and no `m.room.message` entry
- **THEN** the section lists `Send messages: Moderator (50)`

#### Scenario: Unknown power levels
- **WHEN** the room's power levels are unknown
- **THEN** the section shows `Permissions unknown`

#### Scenario: Permissions of an invite
- **WHEN** the room is an invite
- **THEN** no Permissions section is shown

### Requirement: Permission lines
Each permission line SHALL carry its permission, so that commands act on the permission at point. After a re-render, point SHALL stay on the line of the same permission.

#### Scenario: RET on a permission line
- **WHEN** the user presses `RET` on the `Ban users` line
- **THEN** the level prompt for `Ban users` opens

#### Scenario: Re-render keeps the permission line
- **WHEN** point is on the `Invite users` line and the buffer re-renders after a change
- **THEN** point is on the `Invite users` line

### Requirement: Permission keys
In the room info buffer, `S` SHALL change a permission from any line: on a permission line it changes that one, elsewhere it reads the permission with `completing-read`. `!` SHALL toggle read-only from any line.

#### Scenario: S off a permission line
- **WHEN** the user presses `S` on the `Room ID:` line
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: Toggle read-only
- **WHEN** the user presses `!` in the room info buffer of a room where regular members can send messages, and may change it
- **THEN** the room is made read-only

### Requirement: Room info fetches unknown power levels
Opening the room info buffer of a joined room whose power levels are unknown SHALL fetch `GET /rooms/<r>/state/m.room.power_levels/`; a `404` SHALL record empty power levels whose `state_default` is 0. Once recorded, the buffer SHALL re-render. A failed fetch SHALL leave them unknown, silently.

#### Scenario: Fetched on open
- **WHEN** the user opens the room info of a joined room whose power levels are unknown, and the server returns `{"kick": 75}`
- **THEN** the buffer re-renders with `Kick users: Custom (75)`

#### Scenario: Known power levels
- **WHEN** the room's power levels are known
- **THEN** opening the room info sends no power-levels request
