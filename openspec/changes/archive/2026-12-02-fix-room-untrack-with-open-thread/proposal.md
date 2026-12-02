# Proposal

## Why

Issue #71: killing the main room buffer untracks the room even when a thread buffer of the same room is still open. The untracked room keeps only its last message and drops raw events, so the open thread buffer goes stale or empty. Conversely, killing a thread buffer never untracks, so once the main buffer is gone the room can only be released by a kill that never happens.

## What Changes

- A room SHALL stay tracked while any of its buffers (the room buffer or any thread buffer) is live.
- Killing a room or thread buffer SHALL untrack the room only when it was the last live buffer of that room. This covers both orders: main buffer killed with a thread still open (room stays tracked), and last thread buffer killed after the main buffer is gone (room is untracked then, instead of leaking as tracked).
- The room list SHALL be refreshed after a room buffer is killed (its "Buffers" section lists open room buffers), even when a thread buffer keeps the room tracked, and after whichever buffer kill untracks the room.
- Opening a thread buffer does not change tracking (a thread buffer is only opened from the room buffer, which already tracks the room).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-timeline`: "Opening loads data" - killing a room buffer untracks only when no other buffer of the room (room or thread) is live; killing the last thread buffer untracks too.
- `matrix-events`: "Room tracking" - a room is tracked while any of its room or thread buffers is open, and stops being tracked when the last one closes.
- `message-actions`: "Room info and quit" - the Quit scenario untracks the room only when no thread buffer of the room is still open.

## Impact

- `neoment-room.el`: `neoment-room--on-kill` (kill-buffer hook installed by `neoment-room-mode` for both room and thread buffers).
- `test/neoment-room-test.el`: new ERT tests for both kill orders and for the room list refresh when the room buffer is killed with a thread open; existing `neoment-room-open-and-kill` and `neoment-room-kill-drops-reply-quotes` stay valid.
- No API, data format or dependency changes.
