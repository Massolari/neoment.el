# Proposal

## Why

When a sync reports a room under `rooms.leave` (the user left it from another client, or was kicked or banned), `neoment-sync--process-left` forgets the room with `neoment-remove-room` but leaves its room and thread buffers open (issue #195). Those buffers show a room the client no longer tracks, their commands act on a removed room, and because `neoment-has-room` is now nil, `neoment-room--on-kill` does nothing when they are closed later. `neoment-room-leave` already closes every buffer of the room since #105 / #193; a removal from sync should behave the same way.

## What Changes

- When a room is removed locally (by sync, by `neoment-room-leave`, or by the "Not a known room" fallback), every live room and thread buffer of that room is killed.
- The kill logic gets one home: a single helper in `neoment-room.el`, reached from `neoment-remove-room` through a new client hook, so sync (which cannot require `neoment-room`) gets the same behavior as the leave command. `neoment-room-leave` stops killing the buffers itself and relies on the hook.
- Notifications are unchanged: a kick or ban by another user still shows the existing acknowledgement dialog (shown after the buffers close); a self-leave from another client stays silent; the initial sync shows no dialog but still closes the buffers.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-sync`: the "Left rooms" requirement now also requires killing every live room and thread buffer of a removed room.

## Impact

- `neoment-client.el`: new hook `neoment-client-room-removed-functions`, run by `neoment-remove-room`.
- `neoment-room.el`: new helper `neoment-room-kill-buffers`, added to the new hook at load time; `neoment-room-leave` no longer kills buffers inline.
- `neoment-sync.el`: no logic change; it gets the behavior through `neoment-remove-room`.
- Tests: `test/neoment-sync-test.el` gains left-room buffer cases; the leave tests in `test/neoment-actions-test.el` must keep passing unchanged.
- The `room-membership` "Leave room" behavior does not change, so its spec is not modified.
