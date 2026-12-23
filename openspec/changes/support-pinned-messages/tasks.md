# Tasks

## 1. Parse, store and cache the pin list

- [x] 1.1 Add the `pinned-events` slot to `neoment-room` and the in-memory `pinned-id` slot to `neoment-message` in `neoment-client.el`. Verify that `make compile` has no warnings.
- [x] 1.2 Add the pure helpers `neoment-events-pinned-from-content`, `neoment-events-pinned-diff`, `neoment-events-toggle-pinned` and `neoment-events-pinned-content` in `neoment-events.el`. Verify with new tests in `test/neoment-events-test.el`: parsing (strings only, order kept, repeats dropped, missing or non-list `pinned`), diffing (one added, one removed, several, reorder, identical), toggling (append when absent, remove when present, remove the last pin), and that `(neoment-json-encode (neoment-events-pinned-content nil))` is `{"pinned":[]}`.
- [x] 1.3 Add the `m.room.pinned_events` branch to `neoment-events-handle`: old list from `prev_content`, else the stored list for live events, else empty; slot set through `neoment-events--set-room-state`; notice text (`pinned a message` / `unpinned a message` / `changed the pinned messages`) through `neoment-events--add-state-message`, with `pinned-id` when exactly one id changed; return `t`. Verify with tests for every scenario of the "Pinned events state" and "Pinned events timeline text" requirements (state block adds no message, history leaves the slot unchanged but adds the notice, other state key ignored, live event without `prev_content`).
- [x] 1.4 Save and restore `pinned_events` in `neoment-storage.el` (a vector on save; missing or non-list loads as `nil`). Add `"pinned_events"` to the saved-fields test in `test/neoment-events-test.el`, and add a round-trip test, an empty-list round trip and an older-cache test.

## 2. Indicator and notice rendering

- [x] 2.1 In `neoment-room--message-lines`, append the ` (pinned)` decoration after ` (edited)` when the message's id or effective id is in the room's list. Verify with tests in `test/neoment-room-test.el`: a pinned message, an edited pinned message (` (edited) (pinned)`), an unpinned one, the copy filter leaving ` (pinned)` out, and a re-render after a sync removes the pin.
- [x] 2.2 Add `neoment-room-pin-notice-map` (`RET` → `neoment-room-goto-pinned-at-point`) and put it on the lines of state messages with a `pinned-id` unless `neoment-room--read-only-render`. Verify with tests: `RET` on a single-pin notice calls the jump with that id, `RET` on a `changed the pinned messages` notice still composes, and a read-only render has no keymap.

## 3. Pin state fetch, list and jump

- [x] 3.1 Add the optional WHAT argument to `neoment-room--goto-message` and `neoment-room--load-and-find`, and the optional TARGET-TS bound to `neoment-room--load-and-find` (no per-page question; stop when found, history ends, the oldest loaded message is older than TARGET-TS, a request fails, or the buffer is killed). Verify that the existing `R` tests pass unchanged, and add tests for the timestamp-bounded loop: found on the third page with no extra question, passed without finding (`The pinned message was not found in the room timeline`), history exhausted.
- [x] 3.2 Add `neoment-room--fetch-pinned` (GET the state, 404 = empty, record the list and mark the room changed when it differs). Verify with tests stubbing `neoment-api-request`: success records the list, 404 records `nil`, another error records nothing and passes the error on.
- [x] 3.3 Add `neoment-room--goto-pinned` (unavailable, thread reply → thread buffer, room buffer selected from a thread buffer, loaded → `Found pinned message`, not loaded → one question with the date, then the bounded load) and `neoment-room-goto-pinned-at-point`. Verify with tests for each branch, stubbing `y-or-n-p` and history fetches.
- [x] 3.4 Add `neoment-room-list-pinned`: joined check, fetch the state, `No pinned messages in this room`, fetch unloaded events with `/event/` (403/404 → `[Unavailable message] ID`), build `TIME  SENDER: FIRST-LINE` labels with collision suffixes, and prompt newest pin first through `neoment-moderation--choice-table`. Verify with tests stubbing the API and `completing-read`: candidate order, an unloaded event's label, an unavailable event, the fetch error message, the joined check, and that the chosen candidate jumps to its message.

## 4. Toggle the pin

- [x] 4.1 Add `neoment-room-toggle-pin`: message at point, refuse state messages (`Only messages can be pinned`), joined check, `neoment-moderation--state-check` with `"pin messages"`, fetch the state, toggle `neoment-message-id`, send with `neoment-api-send-state`, then `Message pinned` / `Message unpinned` or `neoment-moderation--report-error`. Verify with tests for every scenario of the "Toggle the pin of the message at point" and "Pin permission check" requirements, checking the exact JSON sent (`[]` for the last unpin) and that no request is made when refused.

## 5. Keys, menu and README

- [x] 5.1 Bind `x` and `v` in `neoment-room-mode-map`; add `x` "Pin or unpin" (`:inapt-if-not neoment-room--may-pin-p`) to the Message group and `v` "Pinned messages" to the Navigate group of `neoment-room-menu`. Verify with tests that the keys are bound, that the existing "every room key is in the menu" test passes, and that `neoment-room--may-pin-p` follows the power levels.
- [x] 5.2 Update `README.md`: mention pinned messages in the intro features, add `x` and `v` rows to the room buffer key table, extend the `RET` row (on a pin notice, go to the message), add a short paragraph on pins (indicator, list order, loading history, permission message), and remove pinned messages from "Not supported". Verify by reading the key table against `neoment-room-mode-map`.

## 6. Integration

- [x] 6.1 Run `make compile lint test` in the worktree and verify that it passes with no byte-compile warnings.
- [x] 6.2 Run `openspec validate support-pinned-messages --strict` and verify that it passes.
