# Tasks

## 1. Typing line

- [x] 1.1 In `neoment-room-render-room` (`neoment-room.el`), leave `(neoment-user-id)` out of the typing ids and show no line when none is left. Verify with ERT tests in `test/neoment-room-test.el` for the "Current user and another user typing" and "Only the current user typing" scenarios.

## 2. API helper and option

- [x] 2.1 Add `neoment-api-set-typing (room-id typing)` to `neoment-http.el` as in design.md "API helper". Verify with an ERT test in `test/neoment-compose-test.el` of the method, the percent-encoded path and both bodies (`typing: false` encodes as JSON `false`), and that an error result shows no message.
- [x] 2.2 Add `neoment-send-typing-notifications` (boolean, default `t`) to `neoment-config.el` and a row to the README options table. In `test/test-helper.el`, require `neoment-config` and set the option to nil, so existing request assertions are unaffected. Verify `make compile lint test` passes.

## 3. Typing notifications in compose buffers

- [x] 3.1 Add the notice state, the timer and `neoment-compose--typing-forget`, `neoment-compose--typing-stop` and `neoment-compose--typing-after-change` to `neoment-compose.el`, and add the two local hooks in `neoment-compose-open` after the prefill, as in design.md. Verify with ERT tests, with the option bound to `t` and the time stubbed, for every scenario of "Typing notification while composing" and "End of the typing notification"; call the timer's function to test the pause, and check that no timer is left after each way to close the buffer.
- [x] 3.2 Verify with ERT tests the scenarios of "One typing notice at a time" and "Typing notification option", and the read-only room and edit prefill scenarios, plus a room that is no longer joined.
- [x] 3.3 Add `neoment-compose--typing-forget` to `neoment-http-shutdown-hook` and `neoment-client-reset-hook`. Verify with ERT tests that `neoment-quit` with an active notice sends no typing request and leaves no timer (`test/neoment-quit-test.el`), and that `neoment-client-reset` with an active notice sends none, also when the buffer is killed later.
- [x] 3.4 Describe the typing notices, when they end and the option in the README "Compose buffer" section. Verify the text matches the specs.

## 4. Integration

- [x] 4.1 Run `make compile lint test` and `openspec validate send-typing-notifications --strict`; verify all pass.

## Workflow follow-up

- With a second client in the same room, check by hand, with both the `plz` and `url` backends, that "is typing" appears while composing and goes away after a pause, on `C-c C-c`, `C-c C-k` and `C-x k`, and that Neoment never shows the user in its own `Typing:` line.
- Sync the delta specs into `openspec/specs/` and archive the change after review.
