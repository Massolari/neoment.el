# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, `Access: <access> [J] change`, `History: <label> [H] change` and `Guests: <label> [G] change`; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:` and `Aliases:`; and the members header.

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

### Requirement: Guests line
The `Guests:` line SHALL show the label of the room's guest access (see `room-moderation` Guest access choices), or `Unknown` while the value is not known, followed by the `[G] change` hint in the comment face.

#### Scenario: Guests allowed
- **WHEN** a joined room's guest access is `can_join`
- **THEN** the line after the `History:` line reads `Guests: Allowed [G] change`

#### Scenario: Guest access not known yet
- **WHEN** a joined room's guest access is unknown
- **THEN** the line after the `History:` line reads `Guests: Unknown [G] change`

#### Scenario: No guests line for an invite
- **WHEN** the room is an invite
- **THEN** no `Guests:` line is shown

### Requirement: Room info fetches an unknown guest access
Opening the room info buffer of a joined room whose guest access is unknown SHALL fetch `GET /rooms/<r>/state/m.room.guest_access/` and re-render when it arrives. A `404` SHALL record `forbidden`. Other errors SHALL leave it unknown, with no error shown. A value a sync set while the request was in flight SHALL NOT be replaced. A known value SHALL NOT be fetched.

#### Scenario: Restored room without a cached guest access
- **WHEN** the room info of `!r:s`, whose guest access is unknown, is opened and the fetch returns `{"guest_access": "can_join"}`
- **THEN** the buffer re-renders with `Guests: Allowed [G] change`

#### Scenario: No guest access event on the server
- **WHEN** the fetch answers `404`
- **THEN** the buffer shows `Guests: Forbidden [G] change`

#### Scenario: Known guest access
- **WHEN** the room info of a room whose guest access is `forbidden` is opened
- **THEN** no guest access request is sent

### Requirement: Fetched guest access shown in room info
Any fetch of the guest access that records a value, including the one set guest access makes before its prompt, SHALL re-render the room's open room info buffer, even when the prompt is then cancelled.

#### Scenario: Guest access prompt cancelled after the fetch
- **WHEN** the room info buffer of `!r:s` shows `Guests: Unknown [G] change`, the user presses `G`, the fetch returns `{"guest_access": "can_join"}` and the user cancels the prompt
- **THEN** the buffer shows `Guests: Allowed [G] change`

### Requirement: Guest access key
`G` SHALL change the guest access, following `room-moderation` Change the guest access. It SHALL work from any line of the buffer.

#### Scenario: Change the guest access from a member line
- **WHEN** the user presses `G` on a member line of the room info buffer of a joined room they may change
- **THEN** the guest access prompt opens
