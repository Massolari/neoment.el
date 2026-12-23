# Tasks

## 1. Shared room version helpers

- [x] 1.1 Move `neoment-create--version-number` to `neoment-client.el` as `neoment-room-version-number` and add `neoment-room-versions-from-capabilities` (plist `:default`/`:available` with string versions, nil without `m.room_versions` or with an empty `available`); verify with new ERT tests in `test/neoment-create-test.el` for numeric, non-numeric, symbol keys, missing and empty `m.room_versions`
- [x] 1.2 Rewrite `neoment-create--restricted-version` on the shared helpers; verify the existing `neoment-create-restricted-version` and `neoment-create-run-*-version` tests still pass unchanged (`make test`)

## 2. Upgrade request

- [x] 2.1 Add `neoment-api-upgrade-room (room-id new-version callback)` to `neoment-http.el`: `POST /_matrix/client/v3/rooms/<encoded id>/upgrade` with `{"new_version": V}`, callback `(:ok REPLACEMENT-ROOM)` or `(:error ERR)`; verify with an ERT test asserting method, URL (`%21r%3As`) and JSON body, and the parsed `replacement_room`

## 3. Upgrade command

- [x] 3.1 Add `neoment-moderation--upgrade-version-choices (versions current)` returning the `(LABEL . VERSION)` alist ordered and labelled as in the `room-upgrades` "Upgrade version choice" requirement; verify with ERT tests for the spec's two scenarios
- [x] 3.2 Add the session cache `neoment-moderation--room-versions`, set by each successful capabilities read and cleared from `neoment-client-reset-hook`; verify with an ERT test that a reset clears it
- [x] 3.3 Add `neoment-moderation-upgrade-room (room-id)`: joined check, tombstone refusal, `m.room.tombstone` permission via `neoment-moderation--state-check`, capabilities read, prompts via `neoment-moderation--prompt-later` (`completing-read` then `yes-or-no-p`), request, success message and `neoment-rooms-open-room-when-free` (space-aware), errors via `neoment-moderation--report-error`; verify with ERT tests in `test/neoment-moderation-test.el` covering every `room-upgrades` scenario for permission (low level, `state_default`, v12 creator), already upgraded, invite, missing versions, capabilities error, declined confirmation, request body, success opening the replacement, `M_UNSUPPORTED_ROOM_VERSION` and `M_FORBIDDEN`

## 4. Room buffer and menu

- [x] 4.0 Add `neoment-moderation--may-upgrade-p (room)` in `neoment-moderation.el`: non-nil when the room has no tombstone and `neoment-room-can-send-state-p room "m.room.tombstone"`; verify with ERT tests in `test/neoment-moderation-test.el` for allowed, unknown power levels (allowed), low level and tombstoned

- [x] 4.1 Add `neoment-room-upgrade` (wrapper with `neoment-room--ensure-room-buffer`) and `neoment-room--may-upgrade-p` (wrapping `neoment-moderation--may-upgrade-p` through `neoment-room--menu-allows-p`) in `neoment-room.el`, and the `^` "Upgrade room" entry in the *Room settings* group of `neoment-room-menu`; verify with ERT tests of the predicate (allowed, low level, tombstoned) using `transient--original-buffer` as the existing `--may-*` tests do
- [x] 4.2 Update the README room buffer `M` paragraph (*Room settings* group lists `^`) and replace "upgrading a room" in *Not supported*; verify by reading the rendered sections

## 5. Room info

- [x] 5.1 Render the `Room version:` line after `Room Type:` for joined rooms (`Unknown` when nil, ` (unstable)` from the cache, hint ` [^] upgrade` only when `neoment-moderation--may-upgrade-p`), and bind `^` to a new `neoment-room-info-upgrade` unconditionally; verify with ERT tests of `neoment-room-info-render` for stable, unstable, unknown capabilities, unknown version, low power level (no hint), unstable without the level (`Room version: 1 (unstable)`), tombstoned room (no hint) and invite, of `^` on the `Room ID:` line, and of `^` in a tombstoned room showing `This room has already been upgraded`
- [x] 5.2 On open of a joined room, fetch an unknown version with `neoment-moderation--fetch-room-version` then `neoment-room-info-refresh`, and read capabilities while the cache is empty then refresh; verify with ERT tests that the version arrives in the buffer and that a filled cache sends no capabilities request
- [x] 5.3 Document the `Room version:` line and `^` in the README room information paragraph and key table; verify by reading the rendered section

## 6. Integration checks

- [x] 6.1 Run `make test` and `make lint` and verify both pass with no new warnings
- [x] 6.2 Verify `openspec validate upgrade-room` passes
