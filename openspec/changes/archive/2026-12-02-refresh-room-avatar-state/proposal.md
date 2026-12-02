# Proposal

## Why

Pressing `u` in the rooms list fetches the room's full state, but only re-applies tombstone, name, topic, canonical alias and space children. `m.room.avatar` is filtered out and left out of the change check, so a room whose avatar changed (or was removed) while the client missed it keeps showing the stale avatar after `u`, and `u` reports `No new state` (issue #75).

## What Changes

- `u` also applies the fetched `m.room.avatar` state event: a new `url` replaces the stored avatar, and an event with no usable `url` (empty content, e.g. removed or redacted) clears it.
- An avatar change alone counts as new state, so `u` reports `State updated for <n>` and re-renders.
- When the state changed, an open room info buffer for that room is re-rendered, so it shows the new avatar (or `No image`) without the user pressing `g`. The room info buffer is the only place the avatar is displayed.
- As before, the fetched state adds no timeline state messages, including for the avatar.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `rooms-list`: the "Refresh room state" requirement now also applies `m.room.avatar` and re-renders an open room info buffer of the refreshed room.

## Impact

- `neoment-rooms.el`: `neoment-rooms--refreshed-state-types`, `neoment-rooms--state-snapshot`, `neoment-rooms-refresh-room-state`.
- `neoment-room-info.el`: a small entry point that re-renders the info buffer of a given room, if one is open.
- `test/neoment-rooms-test.el`: new ERT cases.
- No API, storage format or dependency changes. The avatar is already persisted as `avatar_url` by `neoment-storage.el`, and the image cache is keyed by the `mxc://` URL, so a new URL fetches a new image.
