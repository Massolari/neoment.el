# Proposal

## Why

Reopening a room while one of its thread buffers is still open loses the room's newest messages (#329). `neoment-room--on-kill` keeps the room tracked while the thread buffer lives, and `neoment-room-open` then calls `neoment-room-set-tracked` with `t`, which clears the stored messages and the thread history table but keeps `prev-batch`, the raw events table and the gaps. The new buffer then loads history from the old token, so it shows only messages older than those loaded before, or nothing when the token is `end`. Since #348 (thread history) the same clearing also empties the open thread buffer: the replaced thread history table forgets the thread's paging state, and every thread page is then dropped because its events are still in `neoment-room-events`.

## What Changes

- Tracking a room that is already tracked keeps all of its data: messages (thread-only ones included), raw events, pending events, thread history state, history token, gaps and timeline end. Nothing is cleared and no removal hooks run.
- Opening a room buffer for a room that is already tracked and already has a history token (`prev-batch` is a token or `end`) renders the kept messages at once, with point at the newest message, instead of loading a history page. The kept messages are up to date: a tracked room keeps receiving its sync timeline events, and records and fills limited-sync gaps, whether or not a room buffer is open.
- Opening a room buffer for a room that is tracked only by a thread buffer and never loaded room history (`prev-batch` is nil, e.g. a thread opened from the thread list) still loads the first history page from the sync token, as today, but merges it with the kept messages instead of replacing them.
- The history loader no longer treats "tracked, with a token, but no messages" as a first load; that state only existed because of the clearing removed here.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `room-timeline`: adds the requirement "Reopening a room next to its thread buffer": opening a room buffer while the room is still tracked by one of its thread buffers keeps the room's messages and history token and shows them. Modifies "Opening loads data": the first history page is loaded unless the room is already tracked with a history token.
- `pinned-messages`: modifies "Jump to a pinned message": when the room buffer is reopened for a room already tracked with a history token, the message is searched at once in the kept messages instead of after a first history page.
- `message-search`: modifies "Jump to a result": likewise, a result in a room already tracked with a history token is searched at once once its room buffer shows the kept messages.

## Impact

- `neoment-client.el`: `neoment-room-set-tracked` (no-op when tracking an already tracked room).
- `neoment-room.el`: `neoment-room-open` (render kept messages instead of loading when the room is tracked and has a token); `neoment-room--fetch-history` (drop the empty-messages first-load clause and its comment).
- Tests in `test/neoment-room-test.el` (reopen next to a thread buffer, with and without a token, new sync events while closed, gaps, thread buffer keeps working) and `test/neoment-events-test.el` if needed for `neoment-room-set-tracked`.
- No API, storage or dependency changes.
