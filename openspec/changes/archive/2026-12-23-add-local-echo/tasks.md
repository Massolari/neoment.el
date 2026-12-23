# Tasks

## 1. Echoes and events

- [x] 1.1 Create `neoment-echo.el` with the struct, the list, the transaction id → event id map, and functions to add, remove, list by room, and find by transaction id, as in design.md "Echoes live in their own module". Verify with ERT tests in `neoment-events-test.el` for order, per-room listing and removal, and with `make compile lint`.
- [x] 1.2 Extract from `neoment-events--handle-message` the function that converts an event and resolves its reply quote, and add one that builds an echo's message from outgoing content through a JSON round trip. Verify the existing event tests pass, and with ERT tests that a reply, mention, emote and attachment content give the same message fields as the received event, except id and timestamp.
- [x] 1.3 Remove the matching echo in `neoment-events--handle-message` after adding a message. Verify with ERT tests of the "Own event replaces its local echo" scenarios that need no request, in tracked and untracked rooms and through history.

## 2. Timeline

- [x] 2.1 Render the echoes in `neoment-room-render-room` with their state marks and the `neoment-send-error` face, naming the keys with `neoment-room--command-key`. Verify with ERT tests of every scenario of "Local echo position" and "Local echo appearance", and that the unread marker, receipt lines and copied text ignore echoes and marks.
- [x] 2.2 Show thread echoes in the thread buffer or, without one, in the room buffer with ` (in thread)`; refresh the room's buffers when a thread buffer opens or is killed. Verify with ERT tests of "Local echo of a thread message".
- [x] 2.3 Follow the transaction id → event id map in `neoment-room--anchor-position`. Verify with ERT tests of "Cursor when an echo is replaced", for point and window start.
- [x] 2.4 Make `neoment-room-message-at-point` refuse echoes. Verify with ERT tests that each command listed in "Message commands on a local echo" sends nothing and shows the message, that `n`/`p` stop on echoes, and that `K` asks for a member.

## 3. Sending

- [x] 3.1 In `neoment-compose.el`, make `neoment-compose-send` create and send an echo unless `:replace` is given, with one function for the first try and for sending again that handles ok, error, signals and an echo already gone, as in design.md "States and results". Keep `:attempt` and `:callback` for edits. Move the tests that use them with a new message to edits. Verify with ERT tests of "Failed new message", "Send a failed message again", "Local echo of a forwarded message", of the orders sync-answer and answer-sync, and that the fully read marker and read hold change as before.
- [x] 3.2 In `neoment-compose-send-and-close`, close the buffer of a new message at once, keep the #326 path for edits, and refuse when the room is not joined. Update the docstrings, including that of `neoment-compose-cancel`. Move the #326 tests to edits, and verify with ERT tests of "Local echo of a new message", "Sending to a room the user is no longer in" and "End of the typing notification".
- [x] 3.3 Add `neoment-room-send-again` (`y`) and `neoment-room-discard-unsent` (`k`) to `neoment-room-mode-map` and to the *Message* group of `neoment-room-menu`, greyed out off a failed message. Verify with ERT tests of "Send again and discard keys" and "Discard a failed message", and that the test comparing the menu with the keymap passes.
- [x] 3.4 Update the README: the two keys in "Room and thread buffers", `M` menu included, and the sending paragraph of "Compose buffer" (new messages, edits, `*neoment-unsent*`, quitting). Verify the text matches the specs.

## 4. Lost events and lost sessions

- [x] 4.1 After a limited timeline in `neoment-sync--process-joined-room`, fetch the `sent` echoes of the room and flag the others, as in design.md "Events that sync skips". Verify with ERT tests of "Sent message missing from a limited sync", and that a failed fetch keeps the echo and a client replaced meanwhile ignores the answer.
- [x] 4.2 Move unsent texts to `*neoment-unsent*` from the reset and room removal hooks, and drop every echo on `neoment-http-shutdown-hook`. Verify with ERT tests of "Unsent messages when the session or room ends", including the `M_UNKNOWN_TOKEN` order (reset, then callback).

## 5. Integration

- [x] 5.1 Run an ERT test that sends a message, saves the session and marks the room as read while the echo waits, and verify "Nothing else changes".
- [x] 5.2 Run `make compile lint test` and `openspec validate add-local-echo --strict`; verify all pass.

## Workflow follow-up

- By hand, with the `plz` and `url` backends: send text, a reply, a thread message, an attachment and a forward; send with the network off, press `y` after turning it on; press `k`; send two messages quickly.
- Sync the delta specs into `openspec/specs/` and archive the change after review.
