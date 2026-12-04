# Tasks

## 1. Pending events in the timestamp lookup

- [x] 1.1 In `neoment-room-event-timestamp` (`neoment-client.el`), after the raw events table and before the messages, search the values of `neoment-room-pending-events` for an event whose `event_id` is ID and return its `origin_server_ts` when it is a number. Update the docstring. Verify with a new test in `test/neoment-events-test.el`: a reaction whose target is missing goes pending through `neoment-events-handle`, and `neoment-room-event-timestamp` returns its timestamp. The existing `neoment-client-event-timestamp` test still passes.
- [x] 1.2 Add a test that `neoment-room-unread-p` is nil when `fully_read` points at a pending reaction newer than the unread activity (spec scenario "Fully read event is pending"), and a render test in `test/neoment-room-test.el` that the "New messages" marker goes after A and before C when `fully_read` is a pending reaction R at 09:05 (spec scenario "Fully-read event is pending"). Verify with `make test`.

## 2. Kept fully-read timestamp in the room

- [x] 2.1 Add the slot `fully-read-ts` (a cons `(EVENT-ID . TS)` or nil, with a comment) to `neoment-room` in `neoment-client.el`. Add `neoment-room-set-fully-read (room id &optional ts)` and `neoment-room-fully-read-timestamp (room)` as described in design.md decision 3. Both must pass checkdoc and byte-compile cleanly (`make compile lint`).
- [x] 2.2 Make `neoment-room-unread-p` pass the kept timestamp (only when its id matches `fully-read`) as FALLBACK-TS for the fully-read check, and update its docstring. Make `neoment-room-set-read-receipt` call the setter with the receipt's `:event-ts`. Verify with tests: a room whose fully-read reaction is no longer loaded but whose kept TS is newer than the unread activity is read; a kept cons for another id is ignored (a plain `setf` of `fully-read` does not reuse it); the receipt-derived marker keeps the receipt's `:event-ts`. The existing `neoment-client-unread-fully-read-not-loaded` test still passes.
- [x] 2.3 Switch the writers to the setter: the `m.fully_read` handler (`neoment-events.el`), `neoment-api-set-read-markers` (`neoment-http.el`) and the send callback (`neoment-compose.el`). Verify with tests: setting the marker to a loaded reaction and to a pending reaction records its timestamp, and moving it to an unknown id drops the kept one (spec scenarios under "Kept fully-read timestamp"). The existing compose and actions tests on `fully-read` still pass.
- [x] 2.4 In `neoment-events-handle`, before the duplicate check, record the timestamp when the event's `event_id` equals `fully-read`, its `origin_server_ts` is a number and the kept cons is not already for that id (design.md decision 4). Verify with tests: a sync whose account data sets `fully_read` to `$r` and whose timeline then delivers `$r` records the timestamp, for a tracked and an untracked room; the timestamp survives `neoment-room-set-tracked room nil`; and after that the room counts as read while the "New messages" marker still follows the right message when the room is reopened with only A and C loaded.
- [x] 2.5 Make `neoment-room--unread-anchor` (`neoment-room.el`) use `neoment-room-fully-read-timestamp` when FULLY-READ is the room's `fully-read`, falling back to `neoment-room-event-timestamp` otherwise, so the existing anchor tests keep passing. Add a test for the spec scenario "Fully-read event not loaded but its timestamp was kept". Verify with `make test`.

## 3. Persist the timestamp

- [x] 3.1 In `neoment-storage.el`, save `fully_read_ts` (the kept TS when its id equals `fully_read`, else `:null`) next to `fully_read`, and on load set the slot to `(fully_read . fully_read_ts)` only when `fully_read` is a string and `fully_read_ts` is a number. Verify with tests next to the existing storage round-trip test in `test/neoment-events-test.el`: a room with a kept timestamp round-trips through `neoment-json-encode`/`neoment-json-decode` and counts as read against a matching unread activity; a room without one saves a null; data without the key, with null, or with a string value loads with no kept timestamp and no error.

## 4. Review follow-up

- [x] 4.1 Remember `origin_server_ts` with each recent event id of an untracked room (design.md decision 7): `neoment-room-remember-event-id` takes an optional TS, both writers pass it, and `neoment-room-event-timestamp` falls back to `neoment-room-remembered-event-timestamp`. Verify with tests: the table keeps and fills in timestamps without growing; `fully_read` moved in a later sync to a reaction seen earlier while untracked, or while tracked before the buffer closed, keeps its timestamp.
- [x] 4.2 Save `neoment-room-fully-read-timestamp` (live, else kept) as `fully_read_ts`. Verify with a storage test where only the loaded event knows the timestamp.
- [x] 4.3 Share the "kept TS for this id" check between the setter and `neoment-room-kept-fully-read-timestamp` through `neoment-room--kept-timestamp-for`.
- [x] 4.4 Add tests: the arrival hook records the timestamp for an event in a state block and in a history page; an `m.fully_read` echo after `neoment-room-set-tracked room nil` keeps the kept cons. Move the duplicated pending-reaction test helper into `test/test-helper.el`.

## 5. Specs and integration

- [x] 5.1 Run `make compile lint test` and verify everything passes with no warnings.
- [x] 5.2 Run `openspec validate keep-fully-read-timestamp` and verify it reports no errors (the main specs already fail `--strict` on long requirement texts, and the modified "Unread rule" was already over 500 characters).
- [x] 5.3 Check that the "Compact room cache" list in `openspec/specs/session-management/spec.md` is consistent with the new "Cached fully-read marker" requirement after sync (it currently omits `fully_read`); note it in the PR if left for archive.

## Workflow follow-up

- Open a PR that closes #118, have it reviewed, then archive the change and sync the delta specs.
