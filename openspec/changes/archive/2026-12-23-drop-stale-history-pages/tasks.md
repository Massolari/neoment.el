# Tasks

## 1. Ignore history pages requested before the room was untracked

- [x] 1.1 In `neoment-client.el`, add the in-memory field `(history-generation 0)` to the `neoment-room` struct next to `prev-batch`. Its comment says it is advanced whenever the history token is reset, and that it is never written by `neoment-storage`. In the TRACKED nil branch of `neoment-room-set-tracked`, `cl-incf` it next to the reset of `prev-batch`. Verify with `make compile` (no warnings).
- [x] 1.2 In `neoment-room--fetch-history` (`neoment-room.el`), capture `(neoment-room-history-generation room)` when the request is sent. In the callback, keep clearing `neoment-room--first-load` in its buffers. Then, when the result is not an error and the generation changed, call CALLBACK with `(:ok nil)` and do nothing else: no `prev-batch`, gaps, page, `neoment-gap-note-history`, `neoment-gap-fill` or refetch. Errors still go to CALLBACK unchanged. Update the docstring to say so. Verify with `make compile`.
- [x] 1.3 Add ERT tests in `test/neoment-room-test.el` (use `neoment-room-test`, `neoment-test-requests-to "/messages"` and the captured `:callback`, as the nearby tests do), and verify they pass with `make test`:
  - closed: start `neoment-room-load-history` on the tracked room, `neoment-room-set-tracked` nil, answer with a page (`end` "t1", one event): `prev-batch` stays nil, the event is not in the room's messages, the callback got `(:ok nil)`.
  - closed and reopened: as above, but `neoment-room-set-tracked` t and a second `neoment-room-load-history` before the first answer. Answer the first one: `prev-batch` stays nil. Answer the second (`end` "t2", a newer event): `prev-batch` is "t2" and the newer event is loaded.
  - empty last page: a stale answer with an empty `chunk` and an `end` sends no further `/messages` request.
  - still tracked: a page that answers a request sent before `neoment-room-set-tracked` t (room kept tracked, as next to a thread buffer) is still applied and sets `prev-batch`.
  - end to end, as in the issue: `neoment-room-open`, `kill-buffer` before the answer, answer with a page whose `end` is a token, then `neoment-room-open` again: the new request's `from` is the sync token, not the late page's `end`.

## 2. Jump does not act once its room buffer was closed

- [x] 2.1 In the `t` branch of `neoment-room--show-room-buffer` (`neoment-room.el`), capture the room's `neoment-room-history-generation` (from `neoment-get-room`) before calling `neoment-room-open`. In the ON-READY lambda, when the room's generation differs from the captured one, show the "closed before the … was reached" warning and do nothing else; otherwise proceed with the found buffer as before, keeping the warning for a missing buffer. Do not check `neoment-room--first-load`. Verify the existing `neoment-search-goto-*` tests still pass with `make test`.
- [x] 2.2 Add an ERT test in `test/neoment-search-test.el` next to `neoment-search-goto-room-buffer-killed`: press `RET` on a result, kill the room buffer, open the room again with `neoment-room-open`, answer the first `/messages` request with a page holding `$m`. Check the warning `The room buffer was closed before the message was reached` is shown, nothing was asked, the new buffer is still loading, and `prev-batch` is nil. Then answer the latest request and check the new buffer shows `$m`. Verify with `make test`.
- [x] 2.3 Add an ERT test in `test/neoment-search-test.el` for two jumps: `RET` on result `$x`, kill the room buffer, `RET` on result `$y`. Answer the second `/messages` request first: point is on `$y` in the new buffer. Then answer the first: the warning `The room buffer was closed before the message was reached` is shown, nothing is asked, no request is sent, point stays on `$y`, and `prev-batch` is the second page's token. Verify it fails without the change of 2.1 and passes with it, with `make test`.

## 3. Integration

- [x] 3.1 Run `make compile lint test` and verify all pass.
