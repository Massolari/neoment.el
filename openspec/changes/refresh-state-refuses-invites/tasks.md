# Tasks

## 1. Refuse `u` on invited rooms

- [x] 1.1 In `neoment-rooms-refresh-room-state` (`neoment-rooms.el`), check `neoment-rooms--invited-at-point-p` after reading the room at point and, when it is an invite, show `You cannot refresh the state of an invited room.` via `neoment-notify--message` instead of calling `neoment-get-room` or sending the request, following the shape of `neoment-rooms-toggle-direct`; verify from the diff that the joined-room path is unchanged
- [x] 1.2 Add a test in `test/neoment-rooms-test.el` (next to `neoment-rooms-refresh-state`) that puts point on an invited room, runs `neoment-rooms-refresh-room-state` inside `neoment-test-with-http`, and asserts the message is shown, no request was recorded in `neoment-test--requests`, and `(neoment-has-room "!i:s")` is nil; verify the new test and the existing `neoment-rooms-refresh-state*` tests pass
- [x] 1.3 Run the full test suite and the lint/byte-compile check (`test/lint.el`) and verify both pass with no new warnings
