# Spec Delta

## MODIFIED Requirements

### Requirement: Room line markers
A room line SHALL show `[joined]` when the user is a member of the room, `[invited]` when the user has a pending invite to it, `[space]` when its `room_type` is `m.space`, `[knock]` when its `join_rule` is `knock` or `knock_restricted`, and `[preview]` when it is not a space, the user is not a member, and its `world_readable` is `true`. A line may show several markers, in that order.

#### Scenario: Joined space
- **WHEN** the user is a member of a listed room whose `room_type` is `m.space`
- **THEN** its line shows `[joined]` and `[space]`

#### Scenario: Invited
- **WHEN** the user has a pending invite to a listed room
- **THEN** its line shows `[invited]`

#### Scenario: Knock restricted
- **WHEN** a listed room has `join_rule` `knock_restricted`
- **THEN** its line shows `[knock]`

#### Scenario: Public room
- **WHEN** a listed room is public, not a space, not world readable, and the user is neither a member nor invited
- **THEN** its line shows no marker

#### Scenario: World readable room
- **WHEN** a listed room has `world_readable` `true`, is not a space, and the user is not a member
- **THEN** its line shows `[preview]`

#### Scenario: Joined world readable room
- **WHEN** the user is a member of a listed room with `world_readable` `true`
- **THEN** its line shows `[joined]` and not `[preview]`

### Requirement: Directory keys
In the directory buffer, `RET`, `i`, `p`, `s`, `+`, `g` and `S` SHALL act as described above, `q` SHALL quit the window (leaving the buffer), `/` SHALL run `neoment-room-directory`, `f` and `F` SHALL open the room pickers, `l` SHALL toggle the room list and `?` SHALL describe the mode. Every action SHALL work from point with the keyboard.

#### Scenario: Quit window
- **WHEN** the user presses `q` in the directory
- **THEN** its window is quit and the buffer still exists

#### Scenario: Help
- **WHEN** the user presses `?` in the directory
- **THEN** the mode's key bindings are described

#### Scenario: Pick a server
- **WHEN** the user presses `S` in the directory
- **THEN** a server name is read in the minibuffer

#### Scenario: Preview key
- **WHEN** the user presses `p` on a room line in the directory
- **THEN** that room is previewed

## ADDED Requirements

### Requirement: Preview from the directory
`p` on a room line SHALL preview that room without joining (see room-preview), passing the directory's `via` servers (the directory's server for another server's directory) and the entry's `join_rule` and canonical alias for a later join or knock. On a line without a room `p` SHALL show `No room under the cursor` and send no request.

#### Scenario: Preview from another server's directory
- **WHEN** the user presses `p` on a world-readable room in the directory of `other.org`
- **THEN** the room summary request has `other.org` among its `via` servers and the preview of the room opens

#### Scenario: Join from a directory preview
- **WHEN** the user then presses `j` in that preview and picks Join
- **THEN** the join request's `via` contains `other.org`

#### Scenario: No room at point
- **WHEN** point is on the `Loading…` line and the user presses `p`
- **THEN** `No room under the cursor` is shown and no request is sent

### Requirement: Directory preview of joined rooms, spaces and unreadable rooms
`p` on a room the user is a member of SHALL open it, and on a `[space]` line SHALL open that space's buffer without joining. When the entry has `world_readable` `false`, `p` SHALL offer to join or knock as the preview does for a room that cannot be previewed, without requesting messages.

#### Scenario: Preview a joined room
- **WHEN** the user is a member of the room on the line and presses `p`
- **THEN** the room buffer opens and no preview request is sent

#### Scenario: Preview a space
- **WHEN** the user presses `p` on a `[space]` line they have not joined
- **THEN** the space buffer of that space opens and no join request is sent

#### Scenario: Not world readable
- **WHEN** the entry has `world_readable` `false` and `join_rule` `public`, and the user presses `p`
- **THEN** no `/messages` request is sent and `This room can't be previewed; join it to read messages` is asked with Join and Cancel
