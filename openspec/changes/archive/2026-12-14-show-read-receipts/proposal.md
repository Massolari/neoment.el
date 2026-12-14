# Proposal

## Why

neoment only keeps the current user's own main-thread read receipt (for unread state) and drops every other member's `m.receipt`, so the user cannot see who has read what (issue #207). Other Matrix clients show this, and the user, who works from the keyboard only, needs a way to ask "who read this message, and when?" from point.

## What Changes

- Track the latest receipt of every member per thread (`main` for the room timeline, the root id for a thread), from both `m.read` and `m.read.private`, merged across syncs and moving forward only. The current user's own `read-receipt` (unread state) is unchanged.
- Render, after each message in room and thread buffers, a right-aligned decoration line `Read by <names>` listing the members whose latest receipt lands on that message. A receipt on an event that is not rendered (state the buffer does not show, reaction, edit, thread reply in the room buffer) lands on the nearest preceding rendered message. The current user is left out. Past 3 names the line ends with `+N`. Receipts on events that are not loaded are kept and shown once the event is loaded.
- Thread buffers show only receipts whose `thread_id` is the thread root; the room buffer shows only main-thread receipts (`thread_id` missing or `main`).
- New command `neoment-room-show-read-receipts`, bound to `W` and listed in the `M` room menu: for the message at point, show who has read it (receipt at or after it) and the time of their receipt.
- New options: `neoment-show-read-receipts` (default `t`) turns the receipt lines off; `neoment-read-receipt-type` (`public`, the default, or `private`) chooses whether reading a room or thread sends `m.read` or `m.read.private`. The rooms list `r` keeps sending a private receipt.
- `m` (set read marker) becomes thread-aware: in a thread buffer it sends a threaded receipt (`thread_id` = root) for the reply at point instead of moving the room's main receipt and `fully_read` onto a thread reply, and it leaves the room's read receipt, `fully_read` and unread state alone.
- Thread buffers send a threaded receipt (`POST /rooms/<r>/receipt/<type>/<event>` with `thread_id` = root) for the newest thread reply when the buffer is visible and selected, so other clients see the user's thread read state.
- Persist the receipts with the room in `cache.json`, since an incremental sync after a restart does not resend unchanged receipts.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `matrix-events`: the "Read receipts" requirement also tracks other members' and threaded receipts, without changing the current user's receipt.
- `room-timeline`: receipt lines in room and thread buffers, the display option, the receipt type option for automatic read marking, and threaded receipts from thread buffers.
- `message-actions`: the `W` key and room-menu entry listing who read the message at point; `m` sends the configured receipt type, and in a thread buffer a threaded receipt for the reply at point without touching the room's read state.
- `session-management`: the cached room gains a `receipts` field.

## Impact

- `neoment-client.el`: new `receipts` slot on `neoment-room`.
- `neoment-events.el`: `neoment-events--handle-receipt` also stores every member's receipt.
- `neoment-room.el`: receipt placement and line rendering, the new command, key and menu entry, thread receipt sending, receipt type for `mark-read` and `m`, thread-aware `m`.
- `neoment-http.el`: new `neoment-api-send-receipt` for threaded receipts.
- `neoment-config.el`: two new options.
- `neoment-storage.el`: save and load `receipts`.
- README and tests (`test/neoment-events-test.el`, `test/neoment-room-test.el`, storage tests).
- Unread computation for the current user is unchanged.
