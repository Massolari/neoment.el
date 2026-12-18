# Spec Delta

## ADDED Requirements

### Requirement: Preview badge
A tree line of a room (not a space) that the user has not joined and whose hierarchy entry has `world_readable: true` SHALL show an inline `Preview` bubble after the `Suggested` bubble (when present) and before the name. The root line SHALL never show it.

#### Scenario: World readable child
- **WHEN** the hierarchy entry of `!geral:s` has `world_readable: true` and the user has not joined it
- **THEN** the line of `!geral:s` shows the `Preview` bubble before `geral`

#### Scenario: Joined child
- **WHEN** the user has joined the world-readable `!geral:s`
- **THEN** its line shows the `Joined` bubble and no `Preview` bubble

#### Scenario: Not world readable
- **WHEN** the hierarchy entry of `!dev:s` has no `world_readable`, or `world_readable: false`
- **THEN** its line shows no `Preview` bubble

### Requirement: Preview from the space buffer
`p` on a tree line SHALL preview the room of that line without joining (see room-preview), passing the `via` servers from the line's `m.space.child` entry, and its `join_rule` and canonical alias from the hierarchy entry for a later join or knock. On a non-item line `p` SHALL show `No room or space under the cursor` and send no request.

#### Scenario: Preview a child
- **WHEN** point is on the line of `!geral:s`, whose `m.space.child` content has `via` `["s2"]`, and the user presses `p`
- **THEN** the room summary request for `!geral:s` has `s2` among its `via` servers and the preview of `!geral:s` opens

#### Scenario: Join from that preview
- **WHEN** the user then presses `j` in that preview and picks Join
- **THEN** the join request's `via` contains `s2`

#### Scenario: No item at point
- **WHEN** point is on the `Topic:` line and the user presses `p`
- **THEN** `No room or space under the cursor` is shown and no request is sent

### Requirement: Space preview of joined rooms, spaces and unreadable rooms
`p` on a room the user joined SHALL open the room, and on a space line SHALL open that space's buffer. When the item's hierarchy entry has `world_readable: false`, `p` SHALL offer to join or knock as the preview does for a room that cannot be previewed, without requesting messages.

#### Scenario: Unreadable child
- **WHEN** the hierarchy entry of `!dev:s` has `world_readable: false` and `join_rule` `public`, and the user presses `p` on its line
- **THEN** no `/messages` request is sent and `This room can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Preview a joined child
- **WHEN** the user has joined `!geral:s` and presses `p` on its line
- **THEN** the room buffer of `!geral:s` opens

#### Scenario: Preview a sub-space
- **WHEN** the user presses `p` on the line of the sub-space `!sub:s`
- **THEN** the space buffer of `!sub:s` opens and no join request is sent
