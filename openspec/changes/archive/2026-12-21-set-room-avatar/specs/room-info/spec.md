# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:` and `Aliases:`; and the members header.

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

## ADDED Requirements

### Requirement: Avatar setting keys
`O` SHALL set the room avatar from a file, `C` set it from the clipboard image and `D` remove it, following `room-moderation`. They SHALL work from any line of the buffer.

#### Scenario: Set the avatar from the info buffer
- **WHEN** the user presses `O` on the `Room ID:` line of the room info buffer of a joined room they may change
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Remove on an invite
- **WHEN** the user presses `D` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown
