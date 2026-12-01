# Proposal

## Why

Every incoming reply in an untracked room (a room with no open buffer) sends `GET /rooms/<r>/event/<id>` to build a reply quote that is never shown, and adds an entry to the reply cache that is only dropped on a client reset (issue #38). An untracked room keeps only its last message for the room list, the room list preview and notifications never show reply quotes, and opening the room's buffer clears its messages and reloads history, so the quote is built again at that point anyway.

## What Changes

- A reply processed in an untracked room SHALL NOT resolve its replied event: no fetch, no reply-cache entry, and no `replying_to` on the stored message.
- Tracked rooms (open buffers) are unchanged: replies still get a placeholder and an asynchronous fetch, and quotes are correct when a buffer is opened because history is reloaded as a tracked room.
- The room list preview and desktop notifications are unchanged; neither reads `replying_to`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: adds a requirement that untracked rooms do not resolve replies, which limits the existing Replies requirement to tracked rooms (Replies itself is left unchanged).

## Impact

- `neoment-events.el`: the reply branch of `neoment-events--handle-message` (currently lines 603-608).
- `test/neoment-events-test.el`: new tests for untracked rooms and for reopening a room.
- No API, storage or dependency change. `cache.json` never stored `replying_to`.
- Closes #38.
