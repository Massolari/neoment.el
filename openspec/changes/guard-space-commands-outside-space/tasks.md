# Tasks

## 1. Guard the space commands

- [x] 1.1 In `neoment-space.el`, add a helper (for example `neoment-space--ensure-buffer`) that signals `(user-error "Not in a space buffer")` when `neoment-space--id` is nil. Verify with `make compile` (no warnings).
- [x] 1.2 Call the helper first in `neoment-space-reload`, before the `let` that reads `neoment-space--id` and bumps `neoment-space--load`. Keep `(interactive)`. Verify that the existing reload/open tests in `test/neoment-space-info-test.el` still pass.
- [x] 1.3 Call the helper first in `neoment-space-add-room` and in `neoment-space-quit`. Verify that the existing add-room and open-and-actions tests still pass.
- [x] 1.4 Add ERT tests to `test/neoment-space-info-test.el` inside `neoment-space-test`, run from a `with-temp-buffer` that is not a space buffer:
  - `neoment-space-reload` signals `user-error` with `Not in a space buffer`, and `neoment-test--requests` holds no `/hierarchy` request (use `should-error ... :type 'user-error` and check the message).
  - `neoment-space-add-room` signals the same `user-error`, with `neoment-rooms-pick` stubbed to fail the test if called, and no request sent.
  - `neoment-space-quit` signals the same `user-error`, and the temp buffer is still live.
  - `g` (`revert-buffer`) in a space buffer opened with `neoment-space-open "!sp:s"` still sends a hierarchy request for `!sp:s`.
  Verify with `make test`.

## 2. Integration check

- [x] 2.1 Run `make compile lint test` and confirm everything passes.
