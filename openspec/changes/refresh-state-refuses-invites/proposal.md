# Proposal

## Why

Pressing `u` on an invited room in the rooms list creates a phantom joined-room entry for that room and sends a `GET /rooms/<r>/state` request that the server rejects, because the user has not joined it (issue #109). The other room-at-point commands (`a`, `l`, `d`, `r`, `N`) already refuse invited rooms with a message; `u` is the odd one out.

## What Changes

- `u` on an invited room shows `You cannot refresh the state of an invited room.` and does nothing else: no request is sent and no joined room is created for the invite.
- `u` on a joined room behaves as before.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `rooms-list`: a new requirement, "Refresh room state refuses invites", says `u` refuses invited rooms with a message. The existing "Refresh room state" requirement is unchanged.

## Impact

- `neoment-rooms.el`: `neoment-rooms-refresh-room-state` gets the same invited-room guard the other room-at-point commands use.
- `test/neoment-rooms-test.el`: a new test for `u` on an invited room.
- No API, dependency or data-format changes.
