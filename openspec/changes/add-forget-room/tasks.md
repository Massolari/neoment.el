# Tasks

## 1. Request and option

- [x] 1.1 Add `neoment-api-forget (room-id callback)` to `neoment-http.el` as in design.md "API helper". Verify with an ERT test in `test/neoment-actions-test.el` that it sends `POST .../rooms/%21r%3As/forget` with an empty object as body, passes on a success and an error, and leaves the local rooms alone.
- [x] 1.2 Add `neoment-forget-on-leave` (default `ask`) to `neoment-config.el`, with its row in `neoment-config--choices`, and to the README options table. Verify with an ERT test that `ask`, `t` and `nil` validate and another value warns.

## 2. Leave and reject

- [x] 2.1 Add `neoment-rooms-forget-left` to `neoment-rooms.el`, and the confirmation, the prefix argument and the forget step to `neoment-room-leave` (`neoment-room.el`), as in design.md "Leave and reject". Bind the option to nil in the existing leave tests. Verify with ERT tests in `test/neoment-actions-test.el` for every scenario of "Leave confirmation", "Forget request" and "Leave and forget result", holding back the leave response to check that the forget is not sent before it, and that `RET` (a nil answer) cancels.
- [x] 2.2 Add the forget choice and step to `neoment-rooms--handle-invite`. Verify with ERT tests in `test/neoment-rooms-test.el` for every scenario of "Invite response", including the choices offered for each value of the option.
- [x] 2.3 Describe leaving and forgetting in the README: the `L` row (with `C-u`) and a short paragraph on what forgetting does and the option. Verify the text matches the specs.

## 3. Removal notice

- [x] 3.1 Call `neoment-sync-acknowledge-function` with the text, the room id or nil, and the room name, following the option, in `neoment-sync--process-left`, and forget at once with `t`, as in design.md "Removal notice". Update the variable's docstring and the acknowledge stubs of the existing tests. Verify with ERT tests in `test/neoment-sync-test.el` for the arguments with each value of the option and every scenario of "Automatic forget after a removal", plus the initial sync and an unknown room.
- [x] 3.2 Rewrite `neoment-sync--acknowledge` with `read-char-from-minibuffer` and the typed confirmation of `f`. Verify with ERT tests, stubbing the prompts, for the scenarios of "Removal notice" and "Forget from the notice", and that `message-box` is not called in a GUI frame (stub `display-graphic-p`). Stacked notices, `C-g` from the timer and an open `M-x` need a real `emacs -nw`: check them on the current Emacs and on 29.1.
- [x] 3.3 Describe the notice and its `f` key in the README paragraph of task 2.3. Verify the text matches the specs.

## 4. Integration

- [x] 4.1 Run `make compile lint test` and `openspec validate add-forget-room --strict`; verify all pass.

## Workflow follow-up

- With a test account, check by hand `L f`, `C-u L`, rejecting and forgetting an invite, and being kicked while typing in a compose buffer, in a GUI frame and in `emacs -nw`.
- Sync the delta specs into `openspec/specs/` and archive the change after review.
