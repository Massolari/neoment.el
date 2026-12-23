# Tasks

## 1. Request

- [x] 1.1 Rename `neoment-sync--knock-name` to the public `neoment-sync-room-name-from-state` (docstring no longer knock-specific), update its caller in `neoment-sync--process-knocked`, and verify the existing knock tests in `test/neoment-sync-test.el` still pass with `make test`
- [x] 1.2 Add `neoment-api-left-rooms (not-rooms callback)` to `neoment-http.el`: `GET /_matrix/client/v3/sync` with the filter of design.md (encoded with `neoment-json-encode`, `not_rooms` only when NOT-ROOMS is non-nil), `timeout=0`, `set_presence=offline`, no `since`/`full_state`, client `:timeout` 120; verify with new tests in `test/neoment-left-rooms-test.el` that decode the captured query: `include_leave` true, timeline limit 1 with `types` `["m.room.member"]`, `not_types` `["*"]` for presence/account data/room account data/ephemeral, no `since` even when the main sync token is set, `set_presence=offline`
- [x] 1.3 Add the helper computing the excluded rooms (joined plus invited ids, nil when more than 50) and verify with tests for 3 rooms (all listed) and 51 rooms (no `not_rooms`)
- [x] 1.4 Rename `neoment-sync--forget-text` to the public `neoment-sync-forget-text` and update its callers in `neoment-sync.el`; add a `:name` key to `neoment-rooms-join-or-knock`, passed as the display name to `neoment-rooms--join` / `neoment-rooms-join-or-open` (default ALIAS) and never as the knock target; verify with tests in `test/neoment-rooms-test.el` that NAME names the joined room in messages, ALIAS still does without it, and a knock still goes to the room id

## 2. Parsing and rendering

- [x] 2.1 Create `neoment-left-rooms.el` (header, commentary, requires as in `neoment-room-directory.el`) with the pure `neoment-left-rooms--entries (response user-id)`: name via `neoment-sync-room-name-from-state`, membership event from timeline then state, status (`left`, `kicked by`, `banned by`, `invite rejected`, `invite withdrawn by`, `knock withdrawn`, `knock declined by`, `unbanned by`, `: <reason>` first line), `<who>` from the sender's member event display name else user id, timestamp/date in `neoment-room-time-zone`, `:space`, `:join-rule`, `:via`, sorted newest first with dateless rooms last by id; verify with tests for each status, the reason, display name vs user id, name/alias/room id fallback, no membership event, ordering, and that calling it leaves `neoment--client` rooms and sync token unchanged
- [x] 2.2 Add `neoment-left-rooms-render (entries loading failed width)` returning the text (name column ≤ 40 with `…`, date, status truncated to width; `Loading…`, `No left rooms`, `Could not load left rooms; press g to try again`), each room line carrying the entry in `neoment-left-rooms-room`; verify with render tests for rooms, loading with and without rooms, empty and failed

## 3. Buffer, loads and command

- [x] 3.1 Add `neoment-left-rooms-mode` (derived from `special-mode`, `hl-line-mode`, `truncate-lines`, header line `Left rooms` / `Left rooms (N)`, `revert-buffer-function` reloading) and its keymap (`f`, `j`, `n`/`p` as `next-line`/`previous-line`, `g`, `q` `quit-window`, `?` `describe-mode`); verify with a test that each key is bound to the expected command
- [x] 3.2 Add the buffer-local state (entries, loading, failed, load counter, client), the load function and its handler: drop responses of an older load, a killed buffer or another client; on error show `Failed to load left rooms: <e>` (rate-limit text for `M_LIMIT_EXCEEDED`) and the error line; on success set entries and render keeping point by room id via `neoment-ui-replace-text`; verify with tests for loading state, empty state, server error, rate limit, stale response after two reloads, killed buffer, client replaced (logout) before the answer, and that the main sync token and client rooms are unchanged after a response with `next_batch`, joined and left rooms
- [x] 3.3 Add the autoloaded `neoment-left-rooms` command (`Not logged in` when logged out; one `*neoment: left rooms*` buffer shown in `neoment-rooms-target-window`; a new buffer loads, an existing one is shown unchanged) and `neoment-left-rooms-reload` (`g`, `Not logged in` when logged out); verify with tests for logged out (no buffer, no request), first open (one request), open again (no request), and reload keeping point on a still-listed room
- [x] 3.4 Add `neoment-left-rooms--kill-buffer` to `neoment-client-reset-hook` (as `neoment-search--kill-buffers`); verify with tests that a reset while the request is in flight kills the buffer and the late response changes nothing, and that after a reset and a login as another account `neoment-left-rooms` creates a new buffer, sends a new request and lists only its rooms

## 4. Actions

- [x] 4.1 Add the shared checks for `f`/`j`: `No room under the cursor` on a line without a room, `Not logged in` without a session, `This list belongs to another session; press g to reload` when the buffer's client is not current; verify with tests that each sends nothing
- [x] 4.2 Add `neoment-left-rooms-forget` (`f`): `yes-or-no-p` `Forget the room <name> for good? `, then `neoment-api-forget`, messages from `neoment-sync-forget-text`; on success remove the entry by room id, re-render on the same line number and show `Forgot room <name>`; on failure show `Could not forget room <name>: <e>` and keep the line; verify with tests that the forget is sent only after a yes, nothing on no, the line stays while pending and on error, and point lands on the next room after removal
- [x] 4.3 Add `neoment-left-rooms-join` (`j`) calling `neoment-rooms-join-or-knock` with `:confirmed t`, `:name` (the entry's name), `:join-rule`, `:via`, `:is-space` and an `:on-joined` that removes the line; verify with tests that the join URL and `via` query are right, success removes the line and opens the room, a refused join shows `Error joining room: <e>` and keeps the line, a `knock` room asks only the reason and sends a knock, and a message about the joined room names it by the entry's name

## 5. Entry points and documentation

- [x] 5.1 In `neoment.el`: require `neoment-left-rooms`, add `("left_rooms" . neoment-left-rooms)` to `neoment-subcommands`, `("x" "Left rooms" neoment-left-rooms)` to the Rooms column of `neoment-menu`, and `neoment-left-rooms-mode` to `neoment--buffer-modes`; verify with tests that the subcommand runs the command and that `neoment-quit` kills the buffer and a later response changes nothing
- [x] 5.2 Update `README.md`: a `neoment-left-rooms` row in the Commands table and a "Left rooms (`neoment-left-rooms-mode-map`)" section under Keys describing the list, its statuses, the keys `f j n p g q ?`, that left rooms stay out of the room list, and what forgetting removes (the room is no longer listed and its history can no longer be read unless the user joins again); verify by reading the rendered section against specs/left-rooms/spec.md

## 6. Integration checks

- [x] 6.1 Run `make compile`, `make lint` and `make test` and verify all pass without warnings
- [x] 6.2 Run `openspec validate add-left-rooms-list --strict` and verify it passes
