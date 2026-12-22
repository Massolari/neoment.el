# Spec Delta

## MODIFIED Requirements

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, `Access: <access> [J] change` and `History: <label> [H] change`; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:` followed, for a joined room, by its addresses (see Addresses in the Links section) and, for an invite, by `Aliases:`; and the members header.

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

### Requirement: Avatar setting keys
`O` SHALL set the room avatar from a file, `C` set it from the clipboard image and `D` remove it, following `room-moderation`. They SHALL work from any line of the buffer, except that `D` on an address line acts on the address (see Address keys).

#### Scenario: Set the avatar from the info buffer
- **WHEN** the user presses `O` on the `Room ID:` line of the room info buffer of a joined room they may change
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Remove on an invite
- **WHEN** the user presses `D` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

#### Scenario: Remove the avatar from a non-address line
- **WHEN** the user presses `D` on the `Room ID:` line of a joined room with an avatar
- **THEN** `Remove the avatar of <room>? ` is asked

### Requirement: Member actions with RET
`RET` on a member, invited or banned line SHALL read an action with `completing-read` (`Action for <member>: `), offering only the actions that apply to that user's membership, and run the chosen one on that user. On an address line `RET` SHALL offer the address actions (see Address actions with RET). Off such lines `RET` SHALL show `No member on this line`.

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

### Requirement: Addresses in the Links section
For a joined room, after `Room ID:`, the Links section SHALL show `Main address: <alias>` (`None`, or `Unknown` while unknown), `Alternative addresses:` followed by `  - <alias>` lines (omitted when there are none), `Local addresses: [A] add` followed by `  - <alias>` lines (`Local addresses: Unknown [A] add` while unknown), `Room directory: Published|Not published|Unknown [V] toggle`, and a hint line. Hints SHALL use the comment face.

#### Scenario: Room with addresses
- **WHEN** `Dev` has main address `#dev:s`, alternative `#d:s`, local addresses `#d:s` and `#dev:s`, and is in the directory
- **THEN** the Links section reads `Room ID: !r:s`, `Main address: #dev:s`, `Alternative addresses:`, `  - #d:s`, `Local addresses: [A] add`, `  - #d:s`, `  - #dev:s`, `Room directory: Published [V] toggle`, then the hint line

#### Scenario: Room without addresses
- **WHEN** a joined room has no published address, no local address and is not in the directory
- **THEN** the section shows `Main address: None`, `Local addresses: [A] add` and `Room directory: Not published [V] toggle`, without `Alternative addresses:`

### Requirement: Address hint line
The Links section of a joined room SHALL end with `[RET] address actions [m] main [p] alternatives [D] remove`, in the comment face.

#### Scenario: Hint shown
- **WHEN** the room info of a joined room is shown
- **THEN** the line after `Room directory:` reads `[RET] address actions [m] main [p] alternatives [D] remove`

### Requirement: Address lines carry their address
The `Main address:` line, when it shows an address, and every address line of the alternatives and local lists SHALL carry that address, so that address commands act on the line at point. Re-rendering SHALL keep point on the line of the same address, in the same list when the address is still listed there, even when lines were added or removed above it.

#### Scenario: Main address line
- **WHEN** point is on `Main address: #dev:s` and the user presses `D`
- **THEN** the removal acts on `#dev:s`

#### Scenario: Point kept on an address after re-rendering
- **WHEN** point is on the local address `#dev:s`, also the main address, and the buffer re-renders after alternative addresses were published
- **THEN** point is on the local address line `#dev:s`

### Requirement: Addresses fetched on open
Opening the room info of a joined room SHALL fetch its local addresses and directory visibility, and its published addresses when unknown (see `room-moderation`), re-rendering the buffer when each arrives.

#### Scenario: Directory visibility on open
- **WHEN** the user opens the room info of `Dev` and the directory fetch answers `{"visibility":"private"}`
- **THEN** the buffer re-renders with `Room directory: Not published [V] toggle`

#### Scenario: Known published addresses
- **WHEN** the user opens the room info of a joined room whose published addresses are known
- **THEN** no `m.room.canonical_alias` request is sent

### Requirement: Address keys
`A` SHALL add a local address, `m` set the main address, `p` set the alternative addresses and `V` toggle the room directory, following `room-moderation`, from any line. `D` on an address line SHALL remove that address when it is a local address, and otherwise ask `Unpublish the address <alias>? ` and unpublish it on yes.

#### Scenario: Add from the info buffer
- **WHEN** the user presses `A` in the room info of a joined room
- **THEN** `New address: #` is read

#### Scenario: Unpublish another server's address
- **WHEN** the user presses `D` on the line of `#dev:other`, published but not a local address, and answers yes
- **THEN** `Unpublish the address #dev:other? ` is asked and it is unpublished, after the permission check

### Requirement: Address removal with unknown local addresses
When the local addresses are unknown, `D` on an address line SHALL fetch them first and then decide between removing and unpublishing. When that fetch fails, `Failed to fetch the addresses of <room>: <error>` SHALL be shown and nothing done.

#### Scenario: Unknown local addresses
- **WHEN** the user presses `D` on the line of `#x:s` while the room's local addresses are unknown, and the fetch lists `#x:s`
- **THEN** `Remove the address #x:s? ` is asked, not the unpublish question

### Requirement: Address actions with RET
`RET` on an address line SHALL read an action with `completing-read` (`Action for <alias>: `) among those that apply: `Make main address` (not the main address), `Publish as alternative` (not published), `Unpublish` (published), `Remove address` (local), and `Copy address`, and run it on that address.

#### Scenario: Local address not published
- **WHEN** the user presses `RET` on the local address `#x:s`, which is not published, in a room with a main address
- **THEN** the actions are `Make main address`, `Publish as alternative`, `Remove address` and `Copy address`

#### Scenario: Copy the address
- **WHEN** the user picks `Copy address` on `#x:s`
- **THEN** `#x:s` is added to the kill ring and `Copied #x:s` is shown
