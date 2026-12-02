# Tasks

## 1. Untrack only on the last room or thread buffer

- [x] 1.1 In `neoment-room.el`, change `neoment-room--on-kill` to run in room and thread buffers alike and call `neoment-room-set-tracked` with nil only when `neoment-room-buffers` of `neoment--room-id` holds no live buffer other than the current one; schedule the deferred `neoment-rooms-refresh` when the killed buffer is a room buffer or the room was untracked; keep the `neoment-has-room` check and update the docstring. Verify with `make compile` (no byte-compile warnings).
- [x] 1.2 Add ERT test `neoment-room-kill-main-keeps-thread-tracked` in `test/neoment-room-test.el`: set up a room buffer and a thread buffer (`neoment-room--setup-buffer` with a root id) for `!r:s` with several messages and a raw event, kill the room buffer, assert the room is still tracked and its messages/events are kept; then kill the thread buffer and assert the room is untracked and keeps only its last message. Verify with `make test`.
- [x] 1.3 Add ERT test `neoment-room-kill-thread-keeps-main-tracked`: with both buffers open, kill the thread buffer first and assert the room stays tracked; kill the room buffer and assert it is untracked. Verify with `make test`.
- [x] 1.4 Add ERT test `neoment-room-kill-main-with-thread-refreshes-rooms`: with a thread buffer open, kill the room buffer and assert the deferred `neoment-rooms-refresh` runs although the room stays tracked. Verify with `make test`.
- [x] 1.5 Confirm existing tests `neoment-room-open-and-kill` and `neoment-room-kill-drops-reply-quotes` still pass unchanged, and run `make lint`; verify the full `make test` run is green.
