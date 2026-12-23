# Tasks

## 1. API wrappers (`neoment-http.el`)

- [x] 1.1 Add `neoment-api--reason-body` and `neoment-api-report-event`, `neoment-api-report-room`, `neoment-api-report-user` next to `neoment-api-redact` (POST; paths via `neoment-api-room-path` / `"/_matrix/client/v3/users/" + neoment-api-encode`; no `score`), per design "Where the code lives"
- [x] 1.2 Add tests in `test/neoment-moderation-test.el` with `neoment-test-with-http`: each wrapper's method, encoded path (`!r:s`, `$e:s`, `@b:s`) and body; an empty or nil reason on an event report gives no body key (the request sends `{}`); a reason with markdown is sent unchanged. Verify with `make test`

## 2. Shared report flow (`neoment-moderation.el`)

- [x] 2.1 Add `neoment-moderation--read-report-reason` (optional vs required; blank answers re-prompt with `A reason is required. `; `C-g` quits) and verify with a test that stubs `read-string` to return `"  "` then `"spam"` and checks both prompts
- [x] 2.2 Add `neoment-moderation--report-result` (kinds `event`/`room`/`user`: success text, `M_UNRECOGNIZED` or bare 404/405 → unsupported for room/user only, `M_NOT_FOUND` → message not found for event only, else `Failed to report WHAT: ERROR`) and verify with tests covering each branch, including `M_NOT_FOUND` on a user report and a bare 404 on an event report falling to the generic message
- [x] 2.3 Add `neoment-moderation-report-room` and `neoment-moderation-report-user` (ensure joined, target via `neoment-moderation--target` with `Report member: `, own id refused with `You cannot report yourself`, `y-or-n-p` with the member label, required reason, request) and verify with tests: confirmation text, decline sends nothing, own id refused before any prompt, not-joined room refused with `Only available in joined rooms`, no power level check (level 0 member can report)

## 3. Room buffer commands (`neoment-room.el`)

- [x] 3.1 Add `neoment-room--report-preview` and `neoment-room-report` (message at point; own message refused; preview question or short question; optional reason; `neoment-message-effective-id`, the original event id, not the edit's `neoment-message-id`) and verify with tests in `test/neoment-actions-test.el`: edited message sends the original id, own message refused, date separator line gives `No message under the cursor`, local echo gives `This message is not in the room yet`, decline sends nothing, long body cut to 40 columns, attachment label used for an empty body, redacted message gets the short question, works in a thread buffer
- [x] 3.2 Add `neoment-room-report-room` and `neoment-room-report-user` (sender at point via `neoment-room--moderation-target`; prefix argument or no message reads a member) and verify with tests for the sender at point and the `C-u` path
- [x] 3.3 Bind `!` to `neoment-room-report` in `neoment-room-mode-map`; add `neoment-room-report-menu` (`m`/`r`/`u`); in `neoment-room-menu` add `("!" "Report message" neoment-room-report)` to *Message*, `("&" "Report" neoment-room-report-menu)` to *Moderation*, and move *Toggle read-only* to `%`. Verify by updating `neoment-actions-key-bindings` (add `!`), `neoment-room-menu-moderation-keys` (`%` → read-only, `!` → report, `&` → report menu, `%` keeps its inapt predicate, report entries have no inapt predicate), adding a report-menu key test, and checking `neoment-room-menu-covers-room-keys` passes with `make test`
- [x] 3.4 Update `README.md`: the room key table gets `!`, the `M` row describes `!`, `&` (report menu) and `%` (read-only, formerly `!`). Verify by reading the rendered table rows

## 4. Room info (`neoment-room-info.el`)

- [x] 4.1 Add `Report` (`neoment-moderation-report-user`) before `Copy user id` for joined, invited and banned lines in `neoment-room-info--member-actions`, not for the own line; update the existing member-actions test in `test/neoment-moderation-test.el` (around line 2406) and add one that picking `Report` asks the user report question. Update README's room info `RET` description. Verify with `make test`

## 5. Integration checks

- [x] 5.1 Run `make compile lint test` and verify no new byte-compile warnings, lint findings or test failures
- [x] 5.2 Run `openspec validate add-content-reporting` and verify it passes

## Workflow follow-up

- Archive the change after review, syncing the delta specs into `message-actions`, `room-moderation` and `room-info`.
