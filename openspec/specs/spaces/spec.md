# spaces Specification

## Purpose

Lets the user browse a Matrix space's full hierarchy, including rooms they have not joined, and open or join rooms and sub-spaces from it.

## Requirements

### Requirement: Space buffer
Opening a space SHALL show the buffer `*neoment-space: <name>*`, without the space ID, with initial content `Loading space...`. It SHALL then fetch `GET /_matrix/client/v1/rooms/<space>/hierarchy`. On failure it shows `Failed to fetch space hierarchy: <e>`.

#### Scenario: Hierarchy fails
- **WHEN** the hierarchy request returns 403
- **THEN** `Failed to fetch space hierarchy: <e>` is shown

#### Scenario: Space buffer name
- **WHEN** the user opens space `!sp:s`, named `Neovim Brasil`
- **THEN** the buffer is named `*neoment-space: Neovim Brasil*`

### Requirement: Space layout
The buffer SHALL show, in order: the space name (title face), an empty line, `Topic:` (bold), then the non-empty topic lines or `No topic`, an empty line, `Rooms:` (bold), then the tree. Each tree line is `<indent><icon>  <name> (<n> members)`, followed by ` - <first topic line...>` in the comment face when there is a topic. The root space comes first. Joined rooms carry an inline `Joined` bubble.

#### Scenario: Unnamed child
- **WHEN** a child has an empty name and is unknown locally
- **THEN** it is shown as `(No Name)`

#### Scenario: Empty space
- **WHEN** the hierarchy has no children
- **THEN** `  No rooms in this space` is shown

### Requirement: Hierarchy order
Children SHALL follow the `children_state` of each space, recursively, with each room or space listed once.

#### Scenario: Room in two sub-spaces
- **WHEN** a room is a child of two sub-spaces
- **THEN** it appears only once

### Requirement: Space actions
RET on an item the user has not joined SHALL ask `Do you want to join this room?` (Join/Cancel). Join uses the `via` servers from `m.space.child` and then opens the room. RET on a joined space opens the space buffer, and on a joined room opens the room. RET on a non-item line shows `No room or space under the cursor`. `q` kills the buffer, `g` reloads, and `f`, `F`, `l` work as in the room buffer.

#### Scenario: Join from space
- **WHEN** the user confirms Join on an unjoined room
- **THEN** a join request with the child's `via` servers is sent, and the room opens on success

### Requirement: Space management permission
The user SHALL be allowed to manage the children of a space exactly when: the space's power levels are unknown, the user is a creator, or the user's level is at least the level for `m.space.child`. The user's level is `users[<user>]`, else `users_default`, else 0. The required level is `events["m.space.child"]`, else `state_default`. A missing `state_default` counts as 50, or as 0 when the space has no power-levels event at all.

#### Scenario: Default moderator requirement
- **WHEN** the space's power levels are `{users: {"@me:s": 0}}` and the user is `@me:s`
- **THEN** the user may not manage the space's children

#### Scenario: Explicit level for space children
- **WHEN** the space's power levels are `{state_default: 50, events: {"m.space.child": 0}}` and the user has no entry in `users`
- **THEN** the user may manage the space's children

#### Scenario: Admin
- **WHEN** the space's power levels are `{users: {"@me:s": 100}}` and the user is `@me:s`
- **THEN** the user may manage the space's children

#### Scenario: Unknown power levels
- **WHEN** the space's power levels are unknown
- **THEN** the user may manage the space's children, and the server decides

#### Scenario: No power-levels event
- **WHEN** fetching the space's power levels returned `404`
- **THEN** every member may manage the space's children

#### Scenario: Version 12 creator
- **WHEN** the user is a creator of a version 12 space whose power levels do not list them
- **THEN** the user may manage the space's children

### Requirement: Space power levels on open
Opening or reloading a space buffer SHALL fetch the space's power levels and creators when the space is a joined room and they are unknown, as opening a room does. Fetching SHALL be silent, and known values SHALL NOT be fetched again.

#### Scenario: Unknown power levels fetched
- **WHEN** the user opens the space buffer of joined space `!sp:s` whose power levels are unknown
- **THEN** `GET /rooms/!sp:s/state/m.room.power_levels/` is sent

#### Scenario: Known power levels not fetched
- **WHEN** the user opens the space buffer of `!sp:s` whose power levels are known
- **THEN** no power-levels request is sent

### Requirement: Add a room to a space
`a` in the space buffer SHALL let the user pick a room from the add candidates with the prompt `Add room to space:`. For the picked room, the client SHALL send `PUT /rooms/<space>/state/m.space.child/<room>` with content `{"via": [<user's server>]}`. On success it shows `Added <room> to <space>` and reloads the buffer. On failure it shows `Error adding room to space: <e>`.

#### Scenario: Room added
- **WHEN** the user presses `a` in the space buffer of `!sp:s`, on server `s`, and picks `!r:s` named `dev`
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!r:s` with `{"via":["s"]}` is sent, and on success `Added dev to Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Server refuses
- **WHEN** the add request returns `403`
- **THEN** `Error adding room to space: <e>` is shown and the buffer is not reloaded

#### Scenario: No permission
- **WHEN** the user presses `a` and may not manage the children of the buffer's space
- **THEN** `You do not have permission to manage rooms in this space` is shown, and no picker opens and no request is sent

### Requirement: Add candidates
The add candidates SHALL be the user's joined rooms and spaces (direct messages included), excluding the buffer's space, every known space whose subtree contains it (to prevent cycles), and its direct children in the hierarchy root's `children_state`. Children known only locally are still candidates. With no candidates, `a` SHALL show `No rooms to add to this space` and open no picker.

#### Scenario: Existing child excluded
- **WHEN** the hierarchy root `!sp:s` lists `!geral:s` in `children_state` and the user is a member of `!geral:s` and `!r:s`
- **THEN** the candidates contain `!r:s` and not `!geral:s` or `!sp:s`

#### Scenario: Ancestor spaces excluded
- **WHEN** `!sp:s` is a child of `!mid:s`, which is a child of `!top:s`, and the user is a member of both
- **THEN** neither `!mid:s` nor `!top:s` is a candidate

#### Scenario: Existing cycle ends
- **WHEN** the local `space_rooms` already hold a cycle of spaces above `!sp:s`
- **THEN** the candidates are computed, each space being visited once, and the spaces of the cycle are not candidates

#### Scenario: Stale local child offered
- **WHEN** the local `space_rooms` of `!sp:s` lists `!stale:s`, which the hierarchy root's `children_state` does not
- **THEN** `!stale:s` is a candidate

#### Scenario: Joined sub-space offered
- **WHEN** the user is a member of space `!other:s`, which is not a child of `!sp:s`
- **THEN** `!other:s` is a candidate

#### Scenario: Direct message offered
- **WHEN** the user is a member of direct-message room `!dm:s`, which is not a child of `!sp:s`
- **THEN** `!dm:s` is a candidate

#### Scenario: No candidates
- **WHEN** every room the user is a member of is `!sp:s` itself or already a child of it
- **THEN** `No rooms to add to this space` is shown and no picker opens

### Requirement: Remove a room from a space
`d` on a tree line other than the root SHALL ask `Remove <room> from <parent>?` (Remove/Cancel). `<parent>` is the space whose `children_state` placed the line in the tree. On Remove, the client SHALL send `PUT /rooms/<parent>/state/m.space.child/<room>` with content `{}`. On success it shows `Removed <room> from <parent>` and reloads. On failure it shows `Error removing room from space: <e>`.

#### Scenario: Direct child removed
- **WHEN** the user presses `d` on the line of `!geral:s` (`geral`), a child of `!sp:s` (`Neovim Brasil`), and picks Remove
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!geral:s` with `{}` is sent, and on success `Removed geral from Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Nested child removed from its sub-space
- **WHEN** the user presses `d` on the line of `!x:s`, listed under sub-space `!sub:s`, and picks Remove
- **THEN** the request targets `/rooms/!sub:s/state/m.space.child/!x:s`

#### Scenario: Cancelled
- **WHEN** the user picks Cancel
- **THEN** no request is sent

#### Scenario: Root line
- **WHEN** the user presses `d` on the line of the root space
- **THEN** `The space itself cannot be removed` is shown and no request is sent

#### Scenario: Not on an item
- **WHEN** the user presses `d` on a line that is not a tree item
- **THEN** `No room or space under the cursor` is shown

#### Scenario: No permission in the parent
- **WHEN** the user may not manage the children of the line's parent space
- **THEN** `You do not have permission to manage rooms in this space` is shown before any prompt, and no request is sent

#### Scenario: Server refuses removal
- **WHEN** the removal request returns `403`
- **THEN** `Error removing room from space: <e>` is shown and the buffer is not reloaded

### Requirement: Suggested badge
A tree line whose entry in its parent's `children_state` has `suggested: true` SHALL show an inline `Suggested` bubble after the `Joined` bubble (when present) and before the name. The root line SHALL never show it.

#### Scenario: Suggested child
- **WHEN** `!sp:s` lists `!geral:s` in `children_state` with content `{"via":["s"],"suggested":true}`
- **THEN** the line of `!geral:s` shows the `Suggested` bubble before `geral`

#### Scenario: Not suggested
- **WHEN** the content of `!off:s` in `children_state` has no `suggested`, or `suggested: false`
- **THEN** the line of `!off:s` shows no `Suggested` bubble

### Requirement: Toggle a suggested room
`s` on a tree line other than the root SHALL send `PUT /rooms/<parent>/state/m.space.child/<room>` with the line's `children_state` content, every non-null key kept, `suggested` set to `true` (or `false` when it was `true`), and `via` set to `[<user's server>]` when it has no non-empty `via`. No confirmation is asked. On success it shows `Marked <room> as suggested in <parent>` or `<room> is no longer suggested in <parent>` and reloads. On failure it shows `Error changing suggested room: <e>`.

#### Scenario: Mark as suggested
- **WHEN** the user presses `s` on the line of `!geral:s` (`geral`), whose content in `!sp:s` (`Neovim Brasil`) is `{"via":["s"]}`
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!geral:s` with `{"via":["s"],"suggested":true}` is sent, and on success `Marked geral as suggested in Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Unmark keeps other keys
- **WHEN** the line's content is `{"via":["s"],"order":"a","suggested":true}`
- **THEN** the request body is `{"via":["s"],"order":"a","suggested":false}` and on success `geral is no longer suggested in Neovim Brasil` is shown

#### Scenario: Missing via filled in
- **WHEN** the line's content is `{"order":"b"}` and the user is on server `s`
- **THEN** the request body is `{"order":"b","suggested":true,"via":["s"]}`

#### Scenario: Null keys left out
- **WHEN** the line's content is `{"via":["s"],"order":null}`
- **THEN** the request body is `{"via":["s"],"suggested":true}`

#### Scenario: Root line not suggestible
- **WHEN** the user presses `s` on the line of the root space
- **THEN** `The space itself cannot be suggested` is shown and no request is sent

#### Scenario: Toggle not on an item
- **WHEN** the user presses `s` on a line that is not a tree item
- **THEN** `No room or space under the cursor` is shown

#### Scenario: Toggle without permission
- **WHEN** the user may not manage the children of the line's parent space
- **THEN** `You do not have permission to manage rooms in this space` is shown and no request is sent

#### Scenario: Server refuses toggle
- **WHEN** the toggle request returns `403`
- **THEN** `Error changing suggested room: <e>` is shown and the buffer is not reloaded

### Requirement: Space identity
A joined room SHALL be a space when the `type` of its `m.room.create` content is `m.space`, or when its `space_rooms` is non-empty (for a room whose type is not known, such as one from a cache of an older version). The room type SHALL be saved in and loaded from the cache. The room list sections, icons, pickers and room information SHALL all use this rule, so a space whose last child was removed stays a space.

#### Scenario: Empty space stays a space
- **WHEN** space `!top:s`, whose create event has `type: "m.space"`, loses its last child
- **THEN** it is still listed in the Spaces section with the space icon

#### Scenario: Room type from the create event
- **WHEN** a sync delivers `m.room.create` with content `{"type":"m.space"}` for `!sp:s`
- **THEN** `!sp:s` is a space even with an empty `space_rooms`

#### Scenario: Room type kept in the cache
- **WHEN** a room with type `m.space` is saved to the cache and loaded back
- **THEN** its type is `m.space`

### Requirement: Space cycles in the room list
The room list's space tree SHALL not show a space again below itself. A cycle of spaces, such as one made by another client, SHALL end instead of recursing.

#### Scenario: Two spaces listing each other
- **WHEN** `!top:s` lists `!sub:s` and `!sub:s` lists `!top:s`, both unfolded
- **THEN** the tree of `!top:s` shows `Top` and `Sub` once each
