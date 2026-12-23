# Proposal

## Why

`C-c C-c` closes the compose buffer as soon as the request starts, so when the send fails (network drop, laptop just woken up, server error, rate limit) the text is gone (issue #326). What the message was attached to is lost with it: the reply target, the thread, the edited message, the uploaded file.

## What Changes

- `C-c C-c` keeps the compose buffer until the server confirms the message. Focus returns to the room at once, as today; the compose window shows `Sending...`, is read-only, and closes by itself on success, normally after a fraction of a second.
- When the send fails, the error is shown and the buffer becomes editable again, with its text, reply target, thread, edited message and attachment. `C-c C-c` tries again.
- `C-c C-c` while the message is being sent does nothing but say so. Sending the same content again after a failure cannot duplicate the message when the server had in fact received it.
- Closing the buffer while it is being sent discards its text: the send continues, and a failure only shows the error.
- A send that gets no answer fails after 60 seconds, so the text is never locked for good. When the session ends meanwhile, the buffer becomes editable again.
- The typing notice still ends when `C-c C-c` is pressed, not when the buffer closes.

No key, command or option is added.

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `message-compose`: sending keeps the buffer until the send succeeds; new requirements for failure, a buffer closed meanwhile, double sends and unanswered sends; when focus moves on close; when the typing notice ends.

## Impact

- `neoment-compose.el`: `neoment-compose-send`, `neoment-compose-send-and-close`, `neoment-compose--close`, `neoment-compose-open`, one `neoment-client-reset-hook` function.
- `neoment-http.el`: `neoment-api-send-event` takes an optional transaction id and sets a timeout.
- README "Compose buffer" section; tests in `test/neoment-compose-test.el`.
- Applies to every compose buffer: new messages, replies, thread messages, edits and attachment captions. Neoment has no encrypted sending, so there is no separate path for it.
- Out of scope: failed uploads (they fail before a compose buffer opens, so there is no text), forwarding (the original message remains), automatic retry, drafts on disk, and `neoment-quit`, which is specified to discard unsent text.
