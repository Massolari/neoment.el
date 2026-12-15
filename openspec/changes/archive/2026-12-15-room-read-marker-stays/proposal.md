# Proposal

## Why

In a room buffer, `m` (`neoment-room-set-read-marker`) moves the read receipt and `fully_read` back to the message at point, but while the buffer stays selected the next re-render (the server's echo of that receipt is enough, and other members' receipts from #207 make re-renders frequent) runs automatic read marking, which sees the room as unread and marks the newest message read again, undoing `m` (issue #211).

Thread buffers keep a marker moved back with `m` (PR #210) by comparing the own thread receipt's `ts` with the newest reply's timestamp. That rule cannot be reused for rooms, and is also wrong for threads: automatic read marking runs on every re-render, so automatic receipts are sent all the time, each stamped with the send time. A message from another user sent just before an automatic receipt but delivered in a later sync has a timestamp at or below that receipt's `ts`, so it is held: the room or thread stays unread, with the "New messages" line above a message the user is looking at, until yet another message arrives. In an active room that is normal use, and clock skew between the local `ts` and server timestamps widens it.

## What Changes

- `m` SHALL record a hold in memory: for a room buffer the timestamp and event id of the room's newest unread activity at that moment, for a thread buffer those of the thread's newest reply at that moment. A failed `m` request removes the hold and shows an error.
- Automatic read marking (entering the buffer, and each re-render while it is selected) SHALL NOT send while the newest relevant message is the held one or has a lower timestamp. Once a newer message arrives, even one with the same millisecond timestamp, the hold is cleared and read marking works as usual.
- Only `m` creates a hold, so automatic receipts never hold anything and the race above goes away for rooms and threads.
- Explicit actions clear the room hold: `r` (mark as read) in the room list, and sending a plain message to the room timeline (which moves `fully_read` to it). Thread replies and edits do not.
- The thread receipt-`ts` check from PR #210 is replaced by the same mechanism; one mechanism serves both buffers.
- The hold is not persisted; after an Emacs restart a marker moved back with `m` is no longer held.
- Clearing the marked unread flag on entering the buffer is unchanged.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `room-timeline`: automatic read marking of a room buffer respects a hold set by `m`; "Automatic thread receipts respect the user's marker" uses the same hold instead of the receipt's `ts`.
- `message-actions`: "Set read marker" records the hold, and removes it with an error message when the request fails.

## Impact

- `neoment-client.el`: a new in-memory slot on `neoment-room` for the holds.
- `neoment-room.el`: `neoment-room-set-read-marker` records the hold; `neoment-room-mark-read` and `neoment-room-mark-thread-read` check and clear it (the thread receipt-`ts` check goes away).
- `neoment-rooms.el` (`r`) and `neoment-compose.el` (sending) clear the room hold.
- `test/neoment-room-test.el`, `test/neoment-rooms-test.el`, `test/neoment-compose-test.el`: new tests for the room hold, equal timestamps, thread replies, failed `m`, the clearing actions, and the race in rooms and threads; existing mark-read and thread tests keep passing.
- No API, storage or dependency change. While a hold is active the room stays unread in the room list.
