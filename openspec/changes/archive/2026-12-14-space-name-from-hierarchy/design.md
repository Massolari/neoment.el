# Design

## Context

`neoment-space.el` gets the space name in three places, all through `neoment-room-display-name` (`neoment-client.el`), which returns the room ID when `neoment--any-room` has no record of the room:

- `neoment-space-render` builds the title line;
- `neoment-space-buffer-name` is called once, in `neoment-space-open`, before any hierarchy has arrived;
- `neoment-space-open-avatar` passes the name to `neoment-media-open-image`, which turns it into the file name.

`neoment-space--name` (used in add/remove/suggested messages) already does "local display name, else hierarchy `name`, else room ID". It reads the buffer-local `neoment-space--hierarchy` and checks `neoment-has-room`, which only covers joined rooms.

The hierarchy is stored in `neoment-space--hierarchy` and rendered at the end of `neoment-space--fetch-page`, once the last page arrives for the current load.

## Goals / Non-Goals

**Goals:**
- One name function for the title line, the buffer name, the avatar file name and the messages.
- Joined and invited spaces look exactly as they do today.

**Non-Goals:**
- Passing the name from the parent space's line when `RET` opens a sub-space, so the buffer would have the right name while loading. Renaming after the load is enough, and it also covers spaces opened in other ways.
- Using the hierarchy `topic` for an unjoined space (separate bug).
- Changing `neoment-room-display-name` itself.

## Decisions

**A pure helper that takes the rooms as an argument.** Add `neoment-space--display-name (room-id rooms)`:

1. if `neoment--any-room` knows ROOM-ID (joined or invited), return `neoment-room-display-name`;
2. otherwise find the entry of ROOMS whose `room_id` is ROOM-ID and return its `name` when it is a non-empty string, else its `canonical_alias` when it is a non-empty string;
3. otherwise return ROOM-ID.

`neoment-space-render` calls it with its ROOMS argument, so render stays a pure function of its inputs and the existing render tests keep working. `neoment-space--name` becomes `(neoment-space--display-name room-id neoment-space--hierarchy)`. `neoment-space-open-avatar` calls it with `neoment-space--id` and `neoment-space--hierarchy`. `neoment-space-buffer-name` gets an optional ROOMS argument and formats `*neoment-space: <name>*` from the helper. With no ROOMS, as in `neoment-space-open`, it gives the same result as today.

*Alternative (the issue's suggestion):* use the hierarchy name first, even for a joined space, and fall back to `neoment-room-display-name`. Not chosen. For a joined space the local name is kept up to date by sync and matches the rooms list and room buffers. The hierarchy `name` can differ, for example a space without `m.room.name`, where the local name comes from the alias or heroes. Local-first changes behavior only for spaces the client does not know, which are exactly the ones the issue is about. It also matches what `neoment-space--name` already does.

*Look up only the space's own entry.* `neoment-space--tree` and `neoment-space--avatar-url` fall back to `(car rooms)` when the space has no entry. The name helper does not: a first entry with a different `room_id` is another room, and its name would mislabel the buffer. The room ID is shown instead.

*`neoment--any-room` rather than `neoment-has-room`.* `neoment-room-display-name` already handles invited rooms (invite name, alias, members), so an invited space keeps its invite name. This also changes `neoment-space--name` for invited rooms, which were looked up in the hierarchy before. Both sources give a name, so the change is harmless.

**Rename after the hierarchy is rendered.** In `neoment-space--fetch-page`, right after the final render inside `with-current-buffer buffer`, call `(rename-buffer (neoment-space-buffer-name space-id neoment-space--hierarchy) t)`. `rename-buffer` with UNIQUE ignores the buffer's own current name, so the call does nothing when the name is unchanged. It never clashes with or overwrites another buffer: a taken name gets a `<2>` suffix. It runs only for a current, successful load. A failed load or a superseded load leaves the name alone. Space buffers are found by `neoment-space--id`, not by name, so renaming does not affect re-opening.

*Alternative:* rename only when the current name contains the room ID. Not chosen, because it is more code for no benefit, and a joined space renamed since the buffer was opened would keep its old name until the next reload anyway.

## Risks / Trade-offs

- [A user who renamed a space buffer by hand loses that name on `g`] → This is rare, and the old buffer name was never stable anyway. Accepted.
- [The buffer shows the room ID while `Loading space...` is displayed] → This is brief and was already the case. The name is fixed as soon as the hierarchy arrives.
- [`canonical_alias` has a `#` and `:`, which end up in the avatar file name] → `neoment-media-open-image` already sanitizes the name it is given (the existing ID case shows `!` and `:` replaced by `_`).
