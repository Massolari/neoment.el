# Spec Delta

## ADDED Requirements

### Requirement: Encryption line
The `Encryption:` line of a joined room SHALL show `Encrypted`, `Not encrypted`, or `Unknown` while the room's encryption is not known. An invite SHALL have no such line.

#### Scenario: Encrypted room
- **WHEN** the room info of an encrypted room is shown
- **THEN** the line after the `Guests:` line reads `Encryption: Encrypted`

#### Scenario: Invite
- **WHEN** the room is an invite
- **THEN** no `Encryption:` line is shown

### Requirement: Room info fetches an unknown encryption
Opening the room info buffer of a joined room whose encryption is unknown SHALL fetch it and re-render when it is learned. A failed fetch SHALL leave it unknown, with no error shown. An open buffer SHALL also re-render when a later send or link preview learns the encryption. A known value SHALL NOT be fetched.

#### Scenario: Unencrypted room
- **WHEN** the room info of a room of unknown encryption is opened and the fetch answers `404 M_NOT_FOUND`
- **THEN** the line becomes `Encryption: Not encrypted`

#### Scenario: Learned by a later send
- **WHEN** the fetch of the open buffer failed and the check of a later send finds that the room is not encrypted
- **THEN** the line becomes `Encryption: Not encrypted`

#### Scenario: Known encryption
- **WHEN** the room info of an encrypted room is opened
- **THEN** no encryption request is sent

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, the `Room version:`, `Access:`, `History:`, `Guests:`, `Encryption:` and `My name here:` lines; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:`, then the addresses (joined) or `Aliases:` (invite); the Permissions section (joined); and the members header.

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
- **THEN** the `My name here:` line follows the `Encryption:` line

#### Scenario: My name line of an invite
- **WHEN** the room is an invite
- **THEN** no `My name here:` line is shown

#### Scenario: Room version line of a joined room
- **WHEN** the room is joined
- **THEN** the `Room version:` line follows the `Room Type:` line and precedes the `Access:` line
