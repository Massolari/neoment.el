# Proposal

## Why

The sync filter asks for one timeline event per room. When two or more events reach an open room between two syncs, only the newest is shown, and nothing says that others are missing until the buffer is closed and opened again (#332). This happens after sleep, after a network drop and in busy rooms.

## What Changes

- After a limited sync of a room with loaded messages, load the skipped events from `/messages` and show them in their place, in the room and thread buffers.
- Load at most 250 events per gap without asking. When more are missing, or a request fails, show a line at that place in the timeline: `Messages are missing here. Press RET here to load them.` `RET` goes on from where loading stopped.
- Send these requests one at a time for the whole client, so that a reconnection does not flood the server.
- Skipped events are treated as history: they never replace newer room state, never notify and never change the unread counts from the server.
- Keep the cursor and window start in place when messages are inserted above them, including a cursor at the end of the buffer or on a line that belongs to no message.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-sync`: rooms with loaded messages fill the gap a limited timeline leaves, within bounds.
- `room-timeline`: a gap that is not filled yet is shown and can be loaded from the keyboard; positions stay in place when messages are inserted above them.
- `matrix-events`: skipped events apply as history.

## Impact

- New `neoment-gap.el`; changes in `neoment-sync.el`, `neoment-room.el` (history page, rendering, position anchors), `neoment-events.el` and `neoment-client.el` (two room slots). README and tests.
- More `GET /rooms/<r>/messages` requests, only for rooms with an open buffer.
- The sync filter, the cache file and closed rooms do not change.
- Works together with the local echoes of #333; see design.md.
