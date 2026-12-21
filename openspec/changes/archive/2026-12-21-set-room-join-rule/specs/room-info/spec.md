# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, `Access: <access> [J] change`; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:` and `Aliases:`; and the members header.

#### Scenario: Favourite room
- **WHEN** the room is a favourite
- **THEN** the Favorite status renders as an active bubble with its `[a] toggle` hint, and the inactive statuses render in the comment face

#### Scenario: Invited room status
- **WHEN** the room is an invite
- **THEN** the Direct Message status line is omitted

#### Scenario: Aliases
- **WHEN** the room has alias `#dev:s`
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

## ADDED Requirements

### Requirement: Access line
The `Access:` line SHALL name the room's join rule: `Public (anyone can join)` for `public`, `Invite only` for `invite`, `Ask to join` for `knock`, `Members of <spaces>` for `restricted`, `Members of <spaces>, or ask to join` for `knock_restricted` (`Space members` and `Space members, or ask to join` when they allow no space), `Other (<rule>)` for any other rule, and `Unknown` while the join rules are not known. `<spaces>` lists the allowed spaces separated by `, `, each by its display name when joined and by its room id otherwise.

#### Scenario: Invite only room
- **WHEN** a joined room's join rule is `invite`
- **THEN** the line reads `Access: Invite only [J] change`

#### Scenario: Restricted room
- **WHEN** a joined room's join rule is `restricted`, allowing the joined space `Team` and the unknown `!x:s`
- **THEN** the line reads `Access: Members of Team, !x:s [J] change`

#### Scenario: Unknown join rules
- **WHEN** a joined room's join rules are not known
- **THEN** the line reads `Access: Unknown [J] change`

### Requirement: Join rule key
`J` SHALL change who can join the room, following `room-moderation` Change the join rule. It SHALL work from any line of the buffer.

#### Scenario: Change the join rule from the info buffer
- **WHEN** the user presses `J` on the `Room ID:` line of the room info buffer of a joined room they may change
- **THEN** `Who can join <room>: ` is read with `completing-read`

#### Scenario: Join rule on an invite
- **WHEN** the user presses `J` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

### Requirement: Join rules fetched on open
Opening the room info of a joined room whose join rules are unknown SHALL fetch them (see `room-moderation` Join rules fetch) and re-render the buffer when they arrive. Known join rules SHALL NOT be fetched.

#### Scenario: Unknown join rules on open
- **WHEN** the user opens the room info of a joined room with unknown join rules and the fetch answers `{"join_rule":"public"}`
- **THEN** the buffer re-renders with `Access: Public (anyone can join) [J] change`

#### Scenario: Known join rules on open
- **WHEN** the user opens the room info of a joined room whose join rule is `invite`
- **THEN** no join rules request is sent
