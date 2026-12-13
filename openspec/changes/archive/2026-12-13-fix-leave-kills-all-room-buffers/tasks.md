# Tasks

## 1. Implementation

- [x] 1.1 In `neoment-room-leave` (neoment-room.el), replace the success-branch `(when (buffer-live-p buffer) (kill-buffer buffer))` with a loop killing every still-live buffer in `(neoment-room-buffers room-id)`
- [x] 1.2 Do the same in the "Not a known room" branch, after `neoment-remove-room`
- [x] 1.3 Remove the now-unused `buffer` binding from the `let*`

## 2. Tests

- [x] 2.1 In `neoment-actions-leave` (test/neoment-actions-test.el), add a case: create a thread buffer of `!r:s` with `neoment-room--setup-buffer` (thread root id set) alongside the test room buffer, leave from the room buffer, assert both buffers are dead
- [x] 2.2 Add a case leaving from the thread buffer, asserting the main room buffer is killed too
- [x] 2.3 Add a case for the "Not a known room" fallback killing both buffers
- [x] 2.4 Assert a buffer of a different room stays live
- [x] 2.5 Run the ERT test suite and byte-compile with no new warnings
