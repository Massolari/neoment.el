# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, `Access: <access> [J] change`, `History: <label> [H] change`, `Guests: <label> [G] change` and `My name here: <name> [n] change [M] avatar` (see My name line); `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:`, then the addresses (joined) or `Aliases:` (invite); for a joined room, the Permissions section; and the members header.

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

## ADDED Requirements

### Requirement: My name line
The `My name here:` line of a joined room SHALL show the user's display name in that room (room name, else global name, else the user id), followed by ` (profile: <global name>)` in the comment face when a room name is set, a global name is known, and they differ, then the hint ` [n] change [M] avatar` in the comment face. It SHALL re-render when the user's name in the room or the global name changes.

#### Scenario: Same name as the profile
- **WHEN** the user's name in `Dev` and the global name are both `Me`
- **THEN** the line reads `My name here: Me [n] change [M] avatar`

#### Scenario: Room nickname
- **WHEN** the user's name in `Dev` is `Captain` and the global name is `Me`
- **THEN** the line reads `My name here: Captain (profile: Me) [n] change [M] avatar`

#### Scenario: Global name unknown
- **WHEN** the user's name in `Dev` is `Captain` and no global name is known yet
- **THEN** the line reads `My name here: Captain [n] change [M] avatar`, and the profile suffix appears once the global name is fetched

### Requirement: Room profile keys
In the room info buffer of a joined room, `n` SHALL run the room display name command and `M` the room avatar command for that room (`C-u M` resets the avatar to the profile avatar), from any line of the buffer, following `user-profile`. In the room info buffer of an invite they SHALL show `Only available in joined rooms`.

#### Scenario: Set my name from the info buffer
- **WHEN** the user presses `n` on a member line of the room info buffer of `Dev`
- **THEN** `Display name in Dev: ` is read

#### Scenario: Reset my avatar from the info buffer
- **WHEN** the user presses `C-u M` in the room info buffer of `Dev`
- **THEN** `Use your profile avatar in Dev? ` is asked and no file is read

#### Scenario: Invite
- **WHEN** the user presses `M` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown
