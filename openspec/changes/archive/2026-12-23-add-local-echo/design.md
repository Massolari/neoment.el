# Design

## Context

See proposal.md for the motivation. Facts that shape the approach:

- A room's messages live in `neoment-room-messages`, keyed by event id. Last message, cache, receipts, read markers, pagination and pins all read that table or `neoment-room-last-activity`. The cache writer lists its fields explicitly.
- `neoment-room-message-at-point` turns the `neoment-message` text property into a message of that table. Every command on a message, in `neoment-room.el` and `neoment-media.el`, goes through it.
- `neoment-room--rerender` keeps point and window starts by that same key, and goes to `point-max` when the key is gone.
- The sync filter asks for **one** timeline event per room. When two events arrive between syncs, the older one is dropped with `limited: true`, and nothing fills the gap. So the event of a message we sent may never arrive.
- Since #326 a compose buffer stays open while sending. The transaction id is kept per compose buffer (`:attempt`), and `neoment-api-send-event` takes a transaction id and fails after 60 seconds.
- The callback never runs after `neoment-http-shutdown` (only `neoment-quit`) or when the client is replaced, except with the error that ended the session, after `neoment-client-reset-hook`.
- `neoment-client-room-removed-functions` runs after the room struct is gone, and the reset hook after the old client is gone.

## Goals / Non-Goals

**Goals:**
- One copy of an unsent message, in one place, with one way to send it again.
- No code that reads received messages has to know about echoes.

**Non-Goals:**
- Filling the gaps of limited syncs in general.
- Inline images in echoes: the attachment bubble is shown, and the image loads with the real event.

## Decisions

### Coexistence with #326: the echo owns new messages, the compose buffer owns edits
| | New message, reply, thread, attachment, forward | Edit |
| --- | --- | --- |
| while sending | echo, compose buffer closed | compose buffer read-only, `Sending...` |
| after a failure | failed echo | compose buffer editable again |
| send again | `y` on the echo | `C-c C-c` in the buffer |
| same transaction id | kept in the echo | `:attempt`, as today |

The echo is created before the compose buffer is closed, so the text always exists in one of them, never in both. The branch is on `:replace`: `neoment-compose-send` keeps `:attempt` and `:callback` for edits only; for anything else it creates the echo and handles the result itself. All of #326's code stays in use for edits.

Alternatives:
- *Keep the compose buffer until the server confirms, and show the echo too.* A failure would then have two copies of the message and two ways to send it. A forward, or a compose buffer the user closed, would still need a retry on the echo.
- *Keep the compose buffer and remove the echo on failure.* One way to retry, but a failed forward has nowhere to stay, and closing the buffer loses the text. The issue asks for failed messages in the timeline.
- *Open a compose buffer again from a failed echo.* Allows changing the text, which #326 allowed. Rejected as a second way to retry. `k` puts the markdown source in the kill ring, so changing a message is `k`, `RET`, yank; the reply target must then be chosen again, and an attachment uploaded again. This is only needed when the message itself is refused, for example as too large.

### Echoes live in their own module, not in the room
New `neoment-echo.el`, requiring only `neoment-client`, holds one list of `neoment-echo` structs in sending order: transaction id, room id, room name, content, `neoment-message`, state (`sending`, `sent`, `failed`), error, event id, and a `missed` flag. Outside the room struct they cannot reach the cache, last message, receipts or pagination, survive the room buffer being closed, and are still there when the removal and reset hooks run.

Alternative: *a slot of `neoment-room`*, as the issue suggests as an example. The room is already gone when its removal hook runs, so saving unsent text would need changes to `neoment-remove-room` and `neoment-client-reset`.

### The echo's message is built by the event code
The content is encoded to JSON and decoded, put in an event with the user as sender and the local time, and converted by the same code as a received message. The part of `neoment-events--handle-message` that converts an event and resolves its reply quote becomes a function both use. The round trip matters: outgoing content holds vectors, which `m.mentions` parsing does not accept. The message id is the transaction id, which cannot equal an event id (`$...`).

### Rendering
`neoment-room--visible-messages` is unchanged, so the unread anchor, receipts and thread read marking ignore echoes. `neoment-room-render-room` runs its date and message loop over those messages followed by the echoes of the buffer, and leaves echoes out of the "anything after the marker" check. State is added to the lines of `neoment-room--message-lines`: `neoment-comment` over the text and a ` (sending...)` decoration, or a decoration line in a new `neoment-send-error` face (inherits `error`) carrying the message's key. Marks are `neoment-decoration`, so copying leaves them out.

A thread echo is shown in the room buffer only while the thread has no live buffer; otherwise the first message of a thread would be visible nowhere, since `t` opens a thread buffer only for a thread that has replies. Opening or killing a thread buffer refreshes the room's buffers.

Rendering uses the normal scheduled refresh (`neoment-client-mark-room-changed`, 0.1 seconds idle).

### Commands
`neoment-room-message-at-point` shows `This message is not in the room yet` and returns nil on an echo. That one check covers every command, media ones included. The silent form returns nil, so moderation asks for a member.

`y` (`neoment-room-send-again`) and `k` (`neoment-room-discard-unsent`) are free both in the room keymap and in `neoment-room-menu`, which must list every key; `S`, `D` and `!` are taken in the menu. `k` is also the usual discard key of Emacs packages, and as it kills to the kill ring it needs no question.

Alternative: *`RET` on the failed message*, as on pin notices. Rejected: the cursor is often on the last line when the user presses `RET` to write a new message.

### States and results
One function sends an echo, for the first try and for `y`: it sets `sending`, sends with the echo's transaction id inside a `condition-case` for `error` and `quit`, and handles the result, ignoring it when the echo is no longer listed (its event arrived, or it was dropped):

- error: `failed`, with the message in the echo area. The room is named, as the user may be elsewhere by then.
- ok: the event id is recorded. If the room already knows that event (raw events when tracked, remembered ids when not), remove the echo; else set `sent`, and fetch the event if `missed`.

The success effects of today (fully read marker, read hold) run on every ok result, even when the echo is gone because its event came first. The marker must not go back, though: a retry can return the id of an old event, and two quick sends can be answered in reverse order. Echoes are numbered as they are added, and the module remembers per room the highest number confirmed; the marker does not move for a lower one. Edits have no number and always move it, as today.

An error is also ignored when the echo has an event id: it belongs to an earlier attempt, for example one quit with `C-g` whose request still ran.

In `neoment-events--handle-message`, after a non-edit message is added, an echo of that room with the same transaction id or event id is removed when the sender is the user. Placed after the duplicate check and after adding, it covers sync, history and fetches, and an event that fails to process keeps its echo.

### Events that sync skips
After a limited timeline is applied to a room, each of its remaining echoes that is `sent` is fetched, and each other one is flagged `missed` for its ok result. That includes `failed` ones: the server may have received the message although the send failed, and sending it again then returns the id of the skipped event. The fetched event goes through `neoment-events-handle-multiple`, which ignores it if it arrived meanwhile. A failed fetch leaves the echo, which the next limited sync, or opening the room again, resolves.

Without this, the first of two quick messages would stay below all later messages until the room is opened again. Alternatives:
- *Turn the confirmed echo into a real message.* It would be sorted by the local clock, permanently.
- *Always fetch the event after sending.* One more request for every message.
- *Raise the filter's limit.* It makes gaps rarer but does not remove them, and changes how every room syncs; it deserves its own issue.

### Keeping the cursor
When an echo is removed because its event arrived, the module records transaction id → event id. `neoment-room--anchor-position` looks the key up there when it is not in the buffer. The text before the end of the message is the same, so the offset is too. A message slot for the transaction id would need the property on every line, for the same result.

The end of the buffer has no character, so no key, and was kept by line and column. Received messages go above the echoes, so after an echo the anchor uses the key of the last line, and resolves to the end of that message.

Anchors also hold their line and column, used when neither key is in the buffer (discarded echo, or thread echo that left the room buffer). This replaces going to `point-max` for every message that is no longer shown. A window start at `point-max` moves to the start of the last line, as the window would be blank.

### Unsent text when the session or room ends
Dropping echoes there, as the issue asks, would lose text that #326 protected: a session can expire on its own, and another user can remove the user from a room. One function on both hooks moves the `body` of the content, the markdown source, of `sending` and `failed` echoes to `*neoment-unsent*` and drops all echoes concerned. The buffer is displayed, not selected, through `neoment--defer`. A function on `neoment-http-shutdown-hook` drops every echo without saving, as quitting discards compose text and the callbacks never run. The buffer is the user's text, so quitting does not kill it.

Alternative: *keep the echoes for the next login.* The new device has another transaction id scope, so a retry could duplicate the message, and another account may log in.

## Risks / Trade-offs

- [A failed message sent again after a later one was confirmed can be new to the server, and then follows the marker, so it can show below the new messages line] → Its answer does not tell whether the event is old; moving the marker back would show other people's read messages as new. The next message sent moves the marker.
- [The echo of a reply sent after its room's buffer was closed has no quote] → Untracked rooms resolve no replies; the final message has it.
- [Server without `transaction_id`, sync first: the message is shown twice until the answer] → Accepted by the issue; it lasts as long as the request.
- [A message rescued to `*neoment-unsent*` while sending may have been received] → Its header says it was not confirmed, not that it was not sent.
- [Two messages sent quickly can be stored in the other order] → Already so today; the echoes keep the sending order until replaced.
- [A failed message in a room without a visible buffer is easy to miss] → The error names the room, and the message is there when the room is opened.
- [A failed message can no longer be changed in place] → See the coexistence decision.
- [A new message below the window is not scrolled into view] → As for any new message today ("Stable re-render").
- [The transaction id map grows by one small entry per sent message] → Cleared when the session ends.
