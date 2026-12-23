# Proposal

## Why

After you send a message, the room shows nothing until the message comes back through `/sync`, so on a slow connection you cannot tell from the timeline whether it is on its way or lost (issue #328). Since #326 a compose window saying `Sending...` stays open meanwhile: the text is safe, but it takes up screen space, a forwarded message has no such window, and a failure must be handled in a separate buffer instead of in the conversation.

## What Changes

- A new message (text, reply, thread message, attachment, forward) appears at the end of the timeline at once, dimmed and marked `(sending...)`. The real event replaces it, without a duplicate and without moving the cursor.
- The compose buffer of a new message closes on `C-c C-c`: its text is now in the timeline. **This replaces the #326 behavior for new messages.** Edits, which have no local echo, keep it unchanged.
- A failed message stays in the timeline with the reason. With the cursor on it, `y` sends it again with the same transaction id, so a message the server already had is not duplicated, and `k` discards it, putting its text in the kill ring. This is the only way to send it again.
- Commands that need a real event (reply, edit, react, pin, redact, ...) say that the message is not in the room yet. Copying its text works.
- When the session ends or the room is left, unsent texts are moved to a `*neoment-unsent*` buffer instead of being lost.
- A sent message that sync skips, because it was not the last event of the sync, is fetched, so that it does not stay at the end of the timeline as an echo.

Out of scope: echoes for edits, reactions and redactions; keeping unsent messages across Emacs restarts or `neoment-quit`; automatic retries and offline queues; editing a failed message in place; recovering other messages that sync skips.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `message-compose`: new messages close the compose buffer at once and become a local echo; failure, sending again and discarding; what happens to unsent messages when the session or room ends; the #326 requirements now cover edits only.
- `room-timeline`: where and how echoes are shown, and the cursor when one is replaced.
- `message-actions`: the keys `y` and `k`, and commands on an echo.
- `matrix-events`: matching an event with its echo, and fetching a sent message that sync skipped.

## Impact

- New `neoment-echo.el`: the in-memory list of echoes.
- `neoment-compose.el`, `neoment-events.el`, `neoment-sync.el`, `neoment-room.el`, `neoment-faces.el` (one new face); no change to `neoment-storage.el`.
- `neoment-api-send-event` already takes a transaction id since #326.
- README "Room and thread buffers" and "Compose buffer" sections; tests in `neoment-compose-test.el`, `neoment-events-test.el`, `neoment-sync-test.el`, `neoment-room-test.el`, `neoment-actions-test.el` and `neoment-quit-test.el`.
