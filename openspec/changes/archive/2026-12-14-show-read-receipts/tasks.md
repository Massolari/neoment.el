# Tasks

## 1. Track member receipts

- [x] 1.1 Add the `receipts` slot (`(make-hash-table :test 'equal)`, thread key → hash user → `(:event-id :ts :event-ts)`) to `neoment-room` in `neoment-client.el`, with a small accessor `neoment-room-thread-receipts (room thread)` returning the user table or nil; verify `make compile` passes.
- [x] 1.2 In `neoment-events--handle-receipt`, for `m.read` and `m.read.private` only, merge every user's receipt into `receipts` under `"main"` (missing or `"main"` `thread_id`) or the `thread_id`, built with `neoment-events--receipt`, replacing only on a greater `ts` or when either `ts` is missing; leave the own-receipt branch unchanged. Return non-nil also when a member receipt changed in a tracked room. Verify with new ERT tests in `test/neoment-events-test.el` for the "Member read receipts" and "Member receipts move forward only" scenarios and "Another member's receipt", and that all existing receipt/unread tests still pass (`make test`).

## 2. Options

- [x] 2.1 Add `neoment-show-read-receipts` (boolean, `t`) and `neoment-read-receipt-type` (`public`/`private`, `public`) to `neoment-config.el`, and a row for each in the README options table; verify `make compile lint` passes.

## 3. Show receipts in room and thread buffers

- [x] 3.1 Add `neoment-room--receipt-placement` in `neoment-room.el` (exact id/effective-id match, else last visible message at or before the event timestamp or the recorded `:event-ts`, via binary search; own user excluded; thread key `"main"` or the buffer's root). Verify with ERT tests in `test/neoment-room-test.el` for "Receipt on a reaction", "Receipt on an event loaded later" and "Thread receipt not in the room buffer".
- [x] 3.2 Compute the placement once in `neoment-room-render` and make `neoment-room--message-lines` append the right-aligned `Read by …` line (newest first, max 3 names, ` +N`, `neoment-comment`, `neoment-decoration`, message props) when `neoment-show-read-receipts` is non-nil. Verify with ERT tests for the "Read receipt line" scenarios (two readers, truncated, own receipt left out, reader moves on, display turned off) and that copying a message still excludes the line.
- [x] 3.3 Document the receipt line and `neoment-show-read-receipts` in the README room buffer section; verify the README describes main vs thread receipts.

## 4. Who-read command

- [x] 4.1 Add `neoment-room-show-read-receipts`: readers placed on the message at point or a later visible message, newest first, `Name (@id)  YYYY-MM-DD HH:MM` in `*neoment-read-receipts*` (`special-mode`, bottom window, `q` quits), or `Nobody else has read this message yet`; `No message under the cursor` off a message. Verify with ERT tests for the "Show who read a message" scenarios.
- [x] 4.2 Bind it to `W` in `neoment-room-mode-map` and add `("W" "Who read" neoment-room-show-read-receipts)` to the Message column of `neoment-room-menu`; verify the existing "every room key is listed" menu test in `test/neoment-actions-test.el` passes and a `M W` test runs the command.
- [x] 4.3 Add the `W` row to the README room-buffer key table, explaining that the time shown is that of the member's latest receipt; verify the README table matches the keymap.

## 5. Receipt type and threaded receipts

- [x] 5.1 Add `neoment-room--read-receipt-key` and use it in `neoment-room-mark-read` and `neoment-room-set-read-marker` instead of the hard-coded `:read`; leave the rooms list `r` on `:read-private`. Verify with ERT tests that the `read_markers` body holds `m.read.private` and no `m.read` when the option is `private`, and `m.read` by default.
- [x] 5.2 Add `neoment-api-send-receipt (room-id type event-id thread-id &optional callback)` in `neoment-http.el` (`POST /rooms/<r>/receipt/<type>/<event>` with `{"thread_id": …}`, ids URL-encoded via `neoment-api-room-path`), storing the own thread receipt in `receipts` first. Verify with an ERT test of the request path and body.
- [x] 5.3 Add `neoment-room-mark-thread-read` (newest visible reply, skip when the own thread receipt is already on it or there are no replies) and call it from `neoment-room-render-buffer` and `neoment-room--on-window-change` for selected thread buffers; errors go to `neoment-notify--error`. Verify with ERT tests for "Read a thread", "Already read" and "Thread without replies", and that the room's `read-receipt`, `fully_read` and `unread` do not change.
- [x] 5.4 Make `neoment-room-set-read-marker` thread-aware: in a thread buffer send `neoment-api-send-receipt` with `neoment-read-receipt-type` and `thread_id` = the root for the reply at point and re-render, without calling `neoment-api-set-read-markers` or touching `read-receipt`, `fully_read` or `unread`; on the root send nothing and show `The thread root belongs to the room timeline`. Verify with ERT tests in `test/neoment-room-test.el` for "Read marker in a thread buffer" and "Read marker on the thread root", and that `m` in a room buffer still sends read markers.
- [x] 5.5 Document `neoment-read-receipt-type`, threaded receipts and `m` in thread buffers in the README; verify the text says the rooms list `r` stays private.

## 6. Persistence

- [x] 6.1 Save `receipts` in `neoment-storage--room-to-json` as `{thread: {user: {event_id, ts, event_ts}}}` and load it in `neoment-storage--room-from-json`, skipping malformed entries and accepting a missing key. Verify with ERT tests for "Receipts survive a restart", "Cache from an older version" and the updated "Saved room fields" key list.

## 7. Review fixes

- [x] 7.1 Place receipts by effective id only, so a receipt on an edit event is placed by the edit's own timestamp; make `neoment-room-event-timestamp` return the edit-data timestamp for an edit id. Verify with ERT tests "Receipt on an edit" (with and without the raw edit event) in `test/neoment-room-test.el`.
- [x] 7.2 Build one id → timestamp table per placement (lazily), use the recorded `:event-ts` first and skip receipts older than the first shown message; `W` shares it through `neoment-room--receipt-placement`. Verify with an ERT test that the table is built once and `neoment-room-event-timestamp` is not called per receipt.
- [x] 7.3 Make automatic thread marking skip when the own thread receipt was set after the newest reply was sent, and remove the root from the replies by id. Verify with ERT tests that `m` survives the server echo and a member receipt re-render, that a newer reply is then marked, and that a thread whose root is not loaded marks its only reply.
- [x] 7.4 Do not save own receipts stored locally (`:is-local`) in `cache.json`. Verify with an ERT test "Local receipt not saved".
- [x] 7.5 Document in the README and design that thread buffers show only threaded receipts for their thread and unthreaded receipts show in the room buffer only.

## 8. Integration

- [x] 8.1 Run `make compile lint test` and `openspec validate show-read-receipts --strict`; verify all pass.
- [ ] 8.2 Manually open a room with other active members, check the `Read by` line moves after a sync, `W` lists readers from point, a thread buffer shows only thread receipts and sends a threaded receipt (visible in another client).

## Workflow follow-up

- Sync the delta specs into `openspec/specs/` and archive the change after review.
