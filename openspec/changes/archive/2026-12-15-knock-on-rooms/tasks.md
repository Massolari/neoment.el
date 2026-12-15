# Tasks

## 1. Knocked set in the client and cache

- [x] 1.1 In `neoment-client.el`, add the `knocked-rooms` slot (`equal` hash table, room id -> name) to `neoment-client` next to `invited-rooms`, and the helpers `neoment-room-knocked-p`, `neoment-knocked-room-ids`, `neoment-knocked-room-name`, `neoment-client-set-knocked`, `neoment-client-clear-knocked` (all nil-safe without a client); make `neoment-remove-room` also clear the knocked entry. Verify with `make compile` and a test in `test/neoment-sync-test.el` (or the client tests) that set/clear/query work and that `neoment-remove-room` clears the entry.
- [x] 1.2 In `neoment-storage.el`, write `knocked_rooms` (id -> name) in `neoment-storage-cache-json` and read it in `neoment-storage-load-cache-json`, tolerating a missing key. Verify with tests next to the existing `cache-json` tests: a round trip keeps `!club:s` -> `Club`, and a cache without `knocked_rooms` loads with no knocked room (spec: Compact room cache).

## 2. Sync

- [x] 2.1 In `neoment-sync.el`, add `neoment-sync--process-knocked` (name from `knock_state.events`: non-empty `m.room.name`, else canonical alias / first `alt_aliases`, else the id; each room inside `neoment-events--guard`; returns the ids) and call it first in `neoment-sync-process`. Verify with `neoment-sync-test.el` tests: a `rooms.knock` entry is knocked with its name, a nameless one uses the id, no joined or invited room is created, and the processing-order test (around line 508) records `knock` before `invite`.
- [x] 2.2 Clear the knocked entry in `neoment-sync--process-invited` and `neoment-sync--process-joined`. Verify with tests: a knocked room arriving in `rooms.invite` becomes an invited room and is no longer knocked; same for `rooms.join` with a joined room.
- [x] 2.3 In `neoment-sync--process-left`, handle a knocked room that is not otherwise known: clear it, do not create a room or call `neoment-remove-room`, and outside the initial sync show `Your knock on <name> was declined` when the removal event's sender is not the user. Verify with tests: declined by `@mod:s` shows the message; a self-leave and an initial-sync leave show nothing; no room or dialog (`neoment-sync-acknowledge-function` not called) in any case; existing `neoment-sync-left-rooms*` tests still pass.

## 3. API

- [x] 3.1 In `neoment-http.el`, extract the `via` list of `neoment-api-join` into `neoment-api--via` and use it there; add `neoment-api-knock (id-or-alias reason via callback)` posting to `/_matrix/client/v3/knock/<encoded>` with that `via`, body `{"reason": ...}` for a non-empty reason and an empty JSON object otherwise (check how `neoment-http-request` treats a nil `:json` and pass an explicit empty object if nil sends no body), recording the knocked entry (name = id-or-alias) on success and calling back with `(:ok ROOM-ID)` or the error. Verify with tests in `test/neoment-actions-test.el` using `neoment-test-with-http`: URL suffix `/knock/%23club%3As`, `:query` `((via "s" "matrix.org"))`, `:json` with and without a reason, knocked entry recorded on success only; the existing join `via` assertion still passes.
- [x] 3.2 Add `neoment-api-room-summary (id-or-alias via callback)`: `GET /_matrix/client/v1/room_summary/<encoded>` with the same `via`. Verify with a test checking method, URL and query, and that the parsed `join_rule` reaches the callback.

## 4. Commands

- [x] 4.1 In `neoment-room.el`, extract the "already joined" lookup of `neoment-join` into `neoment-room--joined-id`, add `neoment-room--knock (target reason)` (success `Knocked on <x>; you'll be invited once a member accepts`, failure `Failed to knock on room <x>: <e>` via `neoment-notify--error`) and the autoloaded `neoment-knock (target reason)` reading `Room id or alias: ` and `Reason (optional): `. Verify with tests: logged out shows `Not logged in` and sends nothing; a joined id/alias shows `Room <x> already joined. Opening...` and opens it; success and `M_FORBIDDEN` failure messages; existing `neoment-actions-join` still passes.
- [x] 4.2 In `neoment-join`, on a join error with `:errcode` `M_FORBIDDEN`, request the summary; for `join_rule` `knock` or `knock_restricted`, `neoment--defer` a prompt `This room requires knocking. Knock? ` that on yes reads `Reason (optional): ` and calls `neoment-room--knock`; in every other case (no, summary error, other join rule, other errcode) show `Failed to join room <x>: <e>` with the join's error. Verify with tests (stub `run-at-time` to call immediately or invoke the deferred function, stub `y-or-n-p`/`read-string`): knock room + yes sends the knock and no join failure; no shows the join failure; `invite` join rule asks nothing; failed summary shows the join error; a 404 join sends no summary request; a `knock_restricted` room whose join succeeds opens without any summary or knock; a `knock_restricted` room whose join is forbidden asks the question.
- [x] 4.3 In `neoment.el`, add `("knock" . neoment-knock)` to `neoment-subcommands` and `("k" "Knock on a room" neoment-knock)` to the Rooms column of `neoment-menu`; add `neoment-knock` to README's command table and to the autoloaded command list in `neoment-readme-symbols-exist`. Verify with `test/neoment-finishing-test.el`: `neoment-command "knock"` calls `neoment-knock` (stubbed), the menu has `k` bound to `neoment-knock` (e.g. via `transient-get-suffix` / `transient-parse-suffix`), and `neoment-readme-symbols-exist` passes.

## 5. Integration

- [x] 5.1 Run `make compile`, `make lint` and `make test` and verify all are clean; run `openspec validate knock-on-rooms --strict` and verify it passes.

## 6. Review fixes

- [x] 6.1 `neoment-join`: use the summary's `membership`: `ban` shows the join error without asking; `knock` (or a locally knocked `room_id`) shows `You already knocked on <x>; waiting for a member to accept`. Verify with tests for both, and for the local knocked set.
- [x] 6.2 Wrap the deferred knock question so an error or quit shows the join error with ` (run M-x neoment-knock to knock)`; verify with a test for an error and a quit, and a test that the question is deferred (not asked from the HTTP callback).
- [x] 6.3 `neoment-api-knock` keeps an existing knocked entry's name; verify with a test.
- [x] 6.4 A knock removed by a `ban` shows `Your knock on <name> was declined and you were banned`; verify with a sync test.
- [x] 6.5 `neoment-knock` rejects an empty target and `@` targets, and points an invited room to its invite, sending nothing; verify with tests. Assert the bytes sent without a reason are `{}`.

## Workflow follow-up

- Archive the change after review, syncing the `room-membership`, `matrix-sync`, `session-management` and `client-configuration` deltas into the main specs.
- When the room directory (#213) lands, connect it: `RET` on a `[knock]` room runs `neoment-knock`'s flow, and `[knocked]` uses `neoment-room-knocked-p`.
