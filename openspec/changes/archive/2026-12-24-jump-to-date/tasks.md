# Tasks

## 1. HTTP helper and page size

- [x] 1.1 Add `neoment-api-timestamp-to-event (room-id ts dir callback)` to `neoment-http.el` next to `neoment-api-room-summary` (v1 path with the encoded room id, `ts` and `dir` query, `(:ok (EVENT-ID . TS))`, errors passed unchanged, a missing `event_id` turned into an error). Verify with ERT tests next to the `room_summary` URL test in `test/neoment-actions-test.el`: URL suffix `/_matrix/client/v1/rooms/%21r%3As/timestamp_to_event`, query `ts`/`dir`, parsed cons, error passthrough.
- [x] 1.2 Add the optional LIMIT argument (default 20) to `neoment-room--fetch-history` and use it for the `limit` query parameter. Verify with a `test/neoment-room-test.el` test that a default call still sends `limit=20` and a call with 100 sends `limit=100`; run `make test` so the existing preview and gap tests that call it still pass.

## 2. Jump to date command

- [x] 2.1 Add the date helpers in `neoment-room.el`: `YYYY-MM-DD` to milliseconds of midnight in `neoment-room-time-zone`, and the future check against today's midnight in that zone. Verify with tests binding `neoment-room-time-zone` to `"UTC0"`: `2026-11-03` gives `1793664000000`; with the current time stubbed to 24 December 2026, `2026-12-25` is future and `2026-12-24` is not.
- [x] 2.2 Add `neoment-room--load-until-event (buffer event-id ts callback)` with the stop conditions from design.md (event in `neoment-room-events`, oldest loaded message older than TS, `prev_batch` `'end`, buffer killed), pages of 100, no question, `Error loading more messages: <e>` on failure; its docstring says it is the seam #321 replaces with `neoment-room-goto-event`. Verify with tests stubbing `neoment-api-request`: three pages until the event is loaded and then CALLBACK; stops at once when the event is already loaded; stops on `'end` and on an older oldest message; stops after a failed page with the error shown; no callback after the buffer is killed; no `y-or-n-p` called.
- [x] 2.3 Factor the "move point to a position" tail of `neoment-room--goto-message` (`push-mark`, anchor skip, window points) into a helper, and add `neoment-room--goto-nearest-message (event-id ts)`: the event's message when shown, else the first shown message at or after TS, else the last shown one. Verify with tests: a reaction at 10:00 between messages of 09:58 and 10:03 lands on 10:03; a thread reply newer than all lands on the last message; point is on the first content character of the header line; the mark is set once; existing `R` and pinned tests still pass.
- [x] 2.4 Add the lookup with the `dir=f` then `dir=b` fallback and the error mapping (`M_UNRECOGNIZED` or 404/405 without `M_NOT_FOUND` -> unsupported; other -> `Error jumping to date: <e>`), and the command `neoment-room-jump-to-date` (ensure a room buffer, read the date with `org-read-date`, future guard, `Looking up <date>...`, run in the room buffer via `neoment-room--show-room-buffer`, load with 2.2, place with 2.3, then `Jumped to <date>` or the other-day variant, or the `No messages after ...` message). Verify with tests stubbing `org-read-date` and `neoment-api-request`: request URL and `ts`; future date sends nothing; `M_NOT_FOUND` then success sends exactly one `dir=b` request and shows the fallback message; two `M_NOT_FOUND` show `No messages found near <date>` and do not move point; `M_UNRECOGNIZED` and a bare 405 show the unsupported message with no second request; `M_FORBIDDEN` shows the error; a loaded event moves point with no history request and sets the mark; an unloaded event goes through the loading helper; the other-day message names the event's date and time; from a thread buffer the room buffer is selected and point moves there.

## 3. Keys and documentation

- [x] 3.1 Bind `j` to `neoment-room-jump-to-date` in `neoment-room-mode-map` and add `("j" "Jump to date" neoment-room-jump-to-date)` after `P` in the "Navigate" group of `neoment-room-menu`. Verify with a test that `(keymap-lookup neoment-room-mode-map "j")` is the command and that the menu's suffixes include it.
- [x] 3.2 Add a `j` row to the room buffer key table in `README.md`, next to `P`, saying it asks for a date (typed, relative like `-2w`, or the calendar), moves to the first message of that day, and `C-u C-SPC` goes back. Verify by reading the rendered table row.

## 4. Integration

## 4. Review fixes

- [x] 4.1 Bind `org-read-date-prefer-future` to nil around `org-read-date`, so a date without a year is this year's. Verify with a test running the real `org-read-date` (calendar popup off, `read-string` answering `11-03`) with today 24 December 2026: the request has the `ts` of 2026-11-03 and nothing is refused. Mention `-mon`/`-2w` in the README `j` row.
- [x] 4.2 Make `neoment-room--goto-nearest-message` return the message it landed on and name that message's time in the other-day text. Verify with a reaction at 07:00 on 9 November before a message at 08:15: `Jumped to 2026-11-07 (first message on 2026-11-09 08:15)`.
- [x] 4.3 Skip state notices when choosing the nearest message. Verify with a reaction at 10:00, a state notice at 10:01 and a message at 10:03: point lands on 10:03, also when the state notice itself is returned.
- [x] 4.4 Record point as an anchor when the jump starts in the room buffer and set the mark there when moving. Verify by moving point while a history page is pending: after it arrives, the mark is where `j` was pressed. `R` and pinned tests unchanged.
- [x] 4.5 Verify with a test that killing the room buffer while the `timestamp_to_event` answer is pending raises no error, shows nothing and sends no further request.

## 5. Integration

- [x] 5.1 Run `make test` and the linter target used by CI (`test/lint.el` through the Makefile) and verify both pass; run `openspec validate jump-to-date --strict` and verify it passes.
