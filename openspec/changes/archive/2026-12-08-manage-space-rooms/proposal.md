# Proposal

## Why

The space buffer lets the user browse a space and join its rooms. It cannot change what the space contains, though: a space admin still has to open another client to add an existing room to the space or take one out of it. Neoment already knows a room's power levels (used to refuse sending messages), so it can offer these actions only to users who are allowed to use them.

## What Changes

- In the space buffer, `a` adds one of the user's joined rooms or spaces to the space shown in the buffer. The candidates come from the room picker (`neoment-rooms-pick`) and exclude the space itself and rooms that are already its direct children. Direct-message rooms are offered too, and the picker shows them with the people icon, so a space can group chats that include DMs. The client sends `PUT /rooms/<space>/state/m.space.child/<room>` with `{"via": [<user's server>]}`. On success it shows `Added <room> to <space>` and reloads the buffer.
- In the space buffer, `d` removes the room or sub-space on the current line from its parent in the tree (the space whose `children_state` listed it). It asks `Remove <room> from <parent>?` (Remove/Cancel) and then sends the same state event with empty content `{}`. On success it shows `Removed <room> from <parent>` and reloads the buffer. The root line cannot be removed.
- In the space buffer, `s` toggles whether the room or sub-space on the current line is suggested in its parent. It re-sends the line's `m.space.child` content with `suggested` flipped and every other key (`via`, `order`) kept, then shows `Marked <room> as suggested in <parent>` or `<room> is no longer suggested in <parent>` and reloads. Suggested lines show an inline `Suggested` bubble, next to the `Joined` one.
- Permission: all three keys refuse up front with `You do not have permission to manage rooms in this space` when the target space's power levels are known and the user's level is below the level needed for the `m.space.child` state event. When the power levels are unknown they fail open, and the server decides.
- Power levels gain `state_default`, which state events need. When the power-levels event has no `state_default`, the default is 50. When the room has no power-levels event at all (`404`), it is 0. The cache stores the new value. A cache written before this change loads with unknown power levels, which are fetched again.
- Opening or reloading a space buffer fetches the space's power levels and creators when they are unknown, as opening a room already does.
- `m.space.child` handling: an event whose content has no non-empty `via` array now **removes** `state_key` from the space's children (`space_rooms`). Today such events are ignored, so a removed child stays in the room list until a restart.

Assumptions (recorded, not asked):
- Adding always targets the space shown in the buffer. To add to a sub-space, the user opens that sub-space's buffer first.
- Only `m.space.child` is written. Setting or clearing `m.space.parent` in the child room is out of scope.
- Creating a new room inside the space and reordering children (`order`) are out of scope.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `spaces`: new requirements for adding a room (`a`), removing a room (`d`), toggling a suggested room (`s`), the `Suggested` badge, the space-management permission check, and fetching the space's power levels when the space buffer opens.
- `matrix-events`: "Room account data and state events" points its `m.space.child` rule to a new "Space children" requirement, which adds removal for content that has no valid `via`.

## Impact

- `neoment-space.el`: new commands `neoment-space-add-room`, `neoment-space-remove-room` and `neoment-space-toggle-suggested`, bound to `a`, `d` and `s`. Tree items carry their `:parent` and their `children_state` `:content`, and suggested lines get a `Suggested` bubble. The buffer opens and reloads with a power-level fetch. The file now requires `neoment-room` (no cycle).
- `neoment-client.el`: `neoment-power-levels-from-content` adds `:state-default`; there is a new predicate `neoment-room-can-send-state-p`; there is a new `neoment-room-remove-space-child`.
- `neoment-events.el`: the `m.space.child` handler removes children.
- `neoment-room.el`: the `404` branch of `neoment-room--fetch-power-levels` records `:state-default 0`.
- `neoment-http.el`: new `neoment-api-send-state` (`PUT /rooms/<r>/state/<type>/<key>`).
- `neoment-storage.el`: power levels in `cache.json` gain `state_default`. When the key is missing, they load as unknown.
- `README.md`: the `a`, `d` and `s` rows of the Space buffer keys table.
- Tests: `test/neoment-space-info-test.el`, `test/neoment-events-test.el`, `test/neoment-room-test.el`, `test/neoment-sync-test.el` (cache).
