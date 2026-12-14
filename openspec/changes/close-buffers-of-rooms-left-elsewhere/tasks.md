# Tasks

## 1. Room-removed hook and shared kill helper

- [x] 1.1 In `neoment-client.el`, add `(defvar neoment-client-room-removed-functions nil ...)` next to `neoment-client-room-changed-functions`, and make `neoment-remove-room` run `(run-hook-with-args 'neoment-client-room-removed-functions room-id)` after the `remhash`/`clrhash` calls. Verify with `make compile` (no warnings).
- [x] 1.2 In `neoment-room.el`, add `neoment-room-kill-buffers (room-id)` near `neoment-room-buffers`. It kills every buffer from `neoment-room-buffers` that is still live, iterating over a snapshot of the list. Verify with `make compile`.
- [x] 1.3 In `neoment-room.el`, right after the helper, add a top-level `(add-hook 'neoment-client-room-removed-functions #'neoment-room-kill-buffers)` so the hook is installed whenever `neoment-room` is loaded (not in `neoment.el`; see design Decision 1). Verify with `make compile`.
- [x] 1.4 In `neoment-room-leave`, remove both inline `(dolist (buffer (neoment-room-buffers room-id)) ...)` kill loops; the kill now happens in `neoment-remove-room` (through `neoment-api-leave` or the "Not a known room" branch). Keep the messages and `neoment-rooms-refresh` calls. Verify that the existing `neoment-actions-leave` tests in `test/neoment-actions-test.el` still pass unchanged (`make test`).

## 2. Sync closes the buffers of left rooms

- [x] 2.1 In `test/neoment-sync-test.el`, add tests that each open real room buffers with `neoment-room--setup-buffer` (add `(require 'neoment-room)` to the file so the hook is installed). Cover: (a) a non-initial kick by `@mod:s` with the room buffer and a thread buffer of `!r:s` open: both are killed and the acknowledgement dialog is still recorded; (b) a self-leave: the buffer is killed and no dialog is recorded; (c) an initial sync (no sync token): the buffer is killed and no dialog is recorded; (d) a buffer of another room `!other:s` stays live. Kill leftover buffers in `unwind-protect`. Verify that the new tests pass with `make test`.
- [x] 2.2 Confirm that `neoment-sync--process-left` needs no code change, because `neoment-remove-room` now runs the hook. Only touch it if a test shows otherwise, for example to keep `name` and `message` computed before removal (already the case). Verify that the existing `neoment-sync-left-rooms` and `neoment-sync-left-room-message-room-name` tests still pass.

## 3. Integration checks

- [x] 3.1 Run `make all` (compile, lint, test) and verify that it finishes without errors or new warnings.
- [x] 3.2 Run `openspec validate close-buffers-of-rooms-left-elsewhere --strict` and verify that it passes.

## Workflow follow-up

- Archive the change after review, syncing the `matrix-sync` "Left rooms" requirement into the main spec.
