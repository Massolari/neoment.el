# Spec Delta

## ADDED Requirements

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
The add candidates SHALL be the joined rooms and spaces of the user, excluding the buffer's space itself, rooms that are already its direct children (in the fetched hierarchy or locally known). Direct-message rooms are candidates like any other room. With no candidates, `a` SHALL show `No rooms to add to this space` and open no picker.

#### Scenario: Existing child excluded
- **WHEN** the hierarchy root `!sp:s` lists `!geral:s` in `children_state` and the user is a member of `!geral:s` and `!r:s`
- **THEN** the candidates contain `!r:s` and not `!geral:s` or `!sp:s`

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
`s` on a tree line other than the root SHALL send `PUT /rooms/<parent>/state/m.space.child/<room>` with the line's `children_state` content, every key kept and `suggested` set to `true`, or to `false` when it was `true`. No confirmation is asked. On success it shows `Marked <room> as suggested in <parent>` or `<room> is no longer suggested in <parent>` and reloads. On failure it shows `Error changing suggested room: <e>`.

#### Scenario: Mark as suggested
- **WHEN** the user presses `s` on the line of `!geral:s` (`geral`), whose content in `!sp:s` (`Neovim Brasil`) is `{"via":["s"]}`
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!geral:s` with `{"via":["s"],"suggested":true}` is sent, and on success `Marked geral as suggested in Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Unmark keeps other keys
- **WHEN** the line's content is `{"via":["s"],"order":"a","suggested":true}`
- **THEN** the request body is `{"via":["s"],"order":"a","suggested":false}` and on success `geral is no longer suggested in Neovim Brasil` is shown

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
