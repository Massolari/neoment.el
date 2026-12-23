# Design

## Context

See proposal.md for the motivation. Facts that shape the approach:

- Every compose buffer (new message, reply, thread, edit, attachment) is sent by `neoment-compose-send-and-close`, which calls `neoment-compose-send` and then `neoment-compose--close`. Attachments are uploaded before the buffer opens. The only other caller of `neoment-compose-send` is `neoment-room-forward`, without a callback.
- The buffer's local variables hold everything needed to send again.
- The callback may run synchronously (`Not logged in`, a request that fails to start with `url.el`), and starting a request may signal (`plz` without curl).
- The callback never runs when `neoment--client` is replaced meanwhile (logout, expired session) or after `neoment-http-shutdown`. `neoment-client-reset-hook` runs on each replacement. Only `neoment-quit` shuts down, and it kills the compose buffers.
- On `M_UNKNOWN_TOKEN` the reset can run first and the callback, with the error, after it.
- `neoment-api-send-event` sets no timeout, so with `url.el` a dead connection can stay pending for a long time.
- `neoment-compose--close` always selects the room window, and passes a window as `one-window-p`'s ALL-FRAMES, which means "the selected frame". Both are fine only when called from the compose window.

## Goals / Non-Goals

**Goals:**
- One copy of the message, the buffer itself, visible until the server has it.

**Non-Goals:**
- An outbox, retry queue or draft storage.
- Aborting a send: the server may already have the message.

## Decisions

### Keep the buffer until the send succeeds
`neoment-compose-send-and-close` ends the typing notice, marks the buffer as sending, selects the room window when it is live, and sends. The mark is a buffer-local `neoment-compose--sending`, set together with `buffer-read-only` and `mode-line-process` (`" Sending..."`) by one helper that also clears them. It is set before sending, because the callback may be synchronous. The callback handles the result for that buffer:

| Result | Buffer live | Buffer killed |
| --- | --- | --- |
| ok | close it, if still marked as sending | nothing |
| error | clear the mark, show the error | show the error |

The existing update of the edited message's mentions stays, for ok results. The buffer is read-only so that text typed after `C-c C-c` cannot vanish when it closes.

Alternatives:
- *Only add the body to the kill ring on failure.* Smallest change, but loses the attachment (needing a new upload), reply target, thread and edit target; loses the text when the callback never runs; and puts text in the clipboard unasked.
- *Add the body to the kill ring when the user closed the buffer and the send fails.* Rejected: closing the buffer is an explicit discard, as it is before sending.
- *Hide the buffer at once and show it again on failure.* Hides the window a moment sooner, but needs code to show it again without disturbing what the user is doing, and leaves the text in an unseen buffer when no result arrives.
- *Keep focus in the compose window until the answer.* Rejected: keys pressed right after sending would hit a read-only buffer.

### Failure does not move focus
The compose window is still on screen, one `C-x o` away. Selecting it from a network callback could redirect keys the user is typing.

### Error reporting
`neoment-compose-send` shows the error itself only when it has no CALLBACK; a CALLBACK reports its own errors. This gives one message instead of a second one that hides the first in the echo area. Forwarding is unchanged.

### Signals
The call to `neoment-compose-send` is wrapped in a `condition-case` for `error` and `quit` that goes through the same failure path, otherwise the buffer would stay locked. `neoment-http-error-message` accepts the message string.

### Session end
A function on `neoment-client-reset-hook` clears the mark of every compose buffer. A callback that still runs with an error afterwards shows it as usual; clearing the mark twice is harmless. A late ok does not close an unmarked buffer, as its text may have changed.

### Timeout
`neoment-api-send-event` passes `:timeout 60`, which both backends support. It also applies to reactions, the other user of the function, where it is equally right. A token refresh before the send has its own 30-second timeout.

### Same transaction id for the same content
After a timeout or a dropped connection the client cannot know whether the server has the message, and this is the main case of the issue. The Matrix server ignores a repeated transaction id, so:

- `neoment-api-send-event` gets an optional TXN-ID, by default a new one.
- `neoment-compose-open` stores a fresh cons `(nil . nil)`, the last attempt as `(CONTENT . TXN-ID)`, in a buffer-local variable. It is passed to `neoment-compose-send` as `:attempt`, which replaces both parts when the content is not `equal` to the stored one, and sends with the stored id.

The content must be compared: reusing the id for changed text would make the server drop the new text. The cons is an explicit argument, not a variable read inside `neoment-compose-send`, so forwarding the same message twice still sends two events.

Alternative: *always a new id.* Rejected: sending again after a lost answer would post the message twice.

### Closing from a callback
`neoment-compose--close` looks for the compose window on all frames, deletes it only when `window-deletable-p` returns `t`, and selects the room window only when the compose window was the selected one.

Leaving the minibuffer restores the window layout from when it was entered. If the send succeeded in between, the compose window would come back showing another buffer. The sending helper therefore also makes every window of the compose buffer dedicated while sending: Emacs does not restore a dedicated window whose buffer was killed. The windows are made undedicated before the buffer is killed, since that could delete their frame.

If the send failed in between, the compose window comes back dedicated, although the buffer is no longer sending. The same happens when returning to a tab left during the send. The helper therefore also adds a buffer-local `window-configuration-change-hook`, which makes the dedication of the buffer's windows match the mark again. It is added on the first send, so a dedication the user chose before is left alone until then.

## Risks / Trade-offs

- [The compose window stays visible for the round trip] → Focus has already moved, so the user can go on, including writing another message in a new buffer.
- [Several unanswered sends each keep a 10-line window, so on a small frame a further compose buffer can take over the room window until they finish] → Accepted: it needs several slow sends at once, and each ends within its timeout.
- [Two messages sent quickly can arrive out of order] → Already so today, since requests run concurrently.
- [`C-c C-k` during a send does not take the message back] → Documented in the README; the message shows up in the room and can be redacted.
- [Buffer closed during a send that then fails] → The text is lost; closing is an explicit discard, and the error is still shown unless the session ended first. Documented in the README.
- [An edit confirmed only through sync can get other mentions, so another transaction id] → The repeated edit has the same text, which is harmless.
- [Tests that stub `neoment-api-send-event` with four arguments or never call its callback rely on the old behavior] → Updated in tasks.md.
