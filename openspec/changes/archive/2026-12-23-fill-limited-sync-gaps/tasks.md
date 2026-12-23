# Tasks

Test files are in `test/`; run with `make test`. Use `neoment-test-with-http` with `pending` answers for requests that overlap.

## 1. History pages

- [x] 1.1 Move the application of a page's `state` and `chunk` from `neoment-room--fetch-history` to `neoment-events-handle-history-page`, in the server's order. Verify with a new test in `neoment-events-test.el` that events with equal timestamps and ages in one page show oldest first, and with the existing history and preview tests.
- [x] 1.2 Add the room slots `gaps` and `timeline-end` to `neoment-client.el`, cleared when the room is untracked and documented as in memory only. Verify with tests that closing the last buffer clears them, that closing one of two does not, and that the cache JSON has neither.

## 2. Recording and filling gaps

- [x] 2.1 Create `neoment-gap.el` with the `neoment-gap` struct and the function that records a gap from a sync timeline (`limited`, `prev_batch`, a since token, tracked), and call it in `neoment-sync--process-joined-room`, taking `stop-id` before and setting `timeline-end` after the timeline is applied. Verify in a new `test/neoment-gap-test.el`: closed room, first sync, no `prev_batch`, not limited, empty timeline.
- [x] 2.2 Implement `neoment-gap-fill`: one request in flight, first in, first out, 50 events, `from`, `to`, 60 s timeout; and its callback: same struct and gap check, apply, end conditions, limit, failure, `neoment-client-mark-room-changed`, next request. Call it at the end of `neoment-sync-process`. Clear the flag on the client reset and HTTP shutdown hooks. Verify with tests for every scenario of `Limited timelines are filled`, `End of a gap`, `Limits of gap loading`, `One gap request at a time`, `Several gaps in one room` and `Late gap answers`, including a repeated `end`, an empty page with a new `end`, and a left room.
- [x] 2.3 In `neoment-room--fetch-history`, drop the gaps recorded before a request that starts from the current sync token when it succeeds; after the first non-empty page set a nil `timeline-end` and nil `stop-id`s, and call `neoment-gap-fill`. Leave preview rooms alone. Verify with tests for a limited sync during the first load, a failed first load followed by `P`, and `P` during a gap request with `prev-batch` unchanged by the gap.
- [x] 2.4 Add tests for `Skipped events apply as history` and `Relations across a gap`: state of every kind handled in history (name, topic, members, power levels, pins), one notification only, counts, last message, unread activity, edits, reactions and redactions to targets before the gap, in the same page, in a later page, and from the sync itself. Verify that they pass.

## 3. Showing gaps

- [x] 3.1 Render the missing messages line in `neoment-room-render-room` for the room and its threads, with both texts, as a decoration. Verify in `neoment-room-test.el` its place between messages, next to a date separator and the unread marker, after the last message, in an empty timeline, before and after a thread's root, and that copying leaves it out.
- [x] 3.2 Add the keymap with `RET` and its command: load further, `Already loading`, and the error message for a manual load only. Verify by calling the key's binding in tests for each case. Document the line, `RET` and the limit in the README's room section.
- [x] 3.3 Anchor positions off a message to the message above them in `neoment-room--position-anchor` and `neoment-room--anchor-position`. Verify with tests for every scenario of `Inserted messages keep positions`: point, a second window's point and window start; end of buffer, typing line, date separator, missing messages line before and after `RET`; and the existing position tests (images, predecessor, tombstone, edits).

## 4. Integration

- [x] 4.1 Add one test that runs syncs through `neoment-sync-process` with an open room and an open thread buffer: a normal sync, a limited one with a two-page gap, a second limited one during the first request, and checks the rendered text of both buffers, the unread counts and the requests sent. Verify that it passes.
- [x] 4.2 Run `make compile`, `make lint` and `make test`, and `openspec validate fill-limited-sync-gaps --strict`. Verify that all succeed.
