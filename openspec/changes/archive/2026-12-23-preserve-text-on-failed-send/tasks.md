# Tasks

## 1. Requests

- [x] 1.1 In `neoment-http.el`, give `neoment-api-send-event` an optional TXN-ID argument (default: a new id) and a 60-second `:timeout`. Verify with ERT tests of the request URL with and without the argument, and of the `:timeout`.
- [x] 1.2 In `neoment-compose-send` (`neoment-compose.el`), add `:attempt` as in design.md "Same transaction id for the same content", and show the error only without a CALLBACK. Update the stub of `neoment-api-send-event` in `neoment-compose-send-attachment-empty-buffer` for the new argument. Verify with ERT tests that equal content reuses the id, changed content does not, two calls without `:attempt` differ, and a failure without CALLBACK still shows `Error sending message: nope`.

## 2. Compose buffer

- [x] 2.1 Change `neoment-compose--close` as in design.md "Closing from a callback". Verify `neoment-compose-edit-prefill-and-cancel` still passes, and with ERT tests that closing with another window selected keeps it selected and that a compose buffer shown in a frame's only window is killed without error.
- [x] 2.2 Add the sending mark and its helper, and change `neoment-compose-send-and-close` to keep the buffer until the result arrives, refuse a second send, and handle ok, error, signals and a killed buffer, as in design.md. Update its docstring and that of `neoment-compose-cancel`. Make the stub in `neoment-compose-send-attachment-empty-buffer` call its callback with `(:ok "$sent")`. Verify with ERT tests, answering `pending` requests by hand, for every scenario of "Compose buffer while sending", "Failed send keeps the message", "Buffer closed while sending" and "No double send"; cover a reply, a thread, an edit and an attachment in the retry test, and `quit` as well as `error` in the signal test.
- [x] 2.3 End the typing notice when the send starts. Verify with an ERT test of "Send still waiting" that `typing: false` is sent once, also after the buffer closes, and that typing after a failed send starts a new notice.
- [x] 2.4 Add the `neoment-client-reset-hook` function that clears the mark. Verify with ERT tests that `neoment-client-reset` during a send leaves the buffer editable with its text, and that an `M_UNKNOWN_TOKEN` answer that expires the session shows the send error and leaves the buffer editable.
- [x] 2.5 Describe in the README "Compose buffer" section what happens while sending, on failure, on `C-c C-c` again and on closing during a send. Verify the text matches the specs.

## 3. Integration

- [x] 3.1 Run `make compile lint test` and `openspec validate preserve-text-on-failed-send --strict`; verify all pass.

## Workflow follow-up

- By hand, with both the `plz` and `url` backends: send with the network off, check the error and that the text stays, turn it on and send again; check that a normal send closes the window quickly and leaves focus in the room.
- Sync the delta spec into `openspec/specs/` and archive the change after review.
