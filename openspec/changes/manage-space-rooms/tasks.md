# Tasks

## 1. State-event permission data

- [x] 1.1 In `neoment-client.el`, make `neoment-power-levels-from-content` add `:state-default`, using the parsed `state_default` or 50 when it is absent or invalid. Update its docstring. Verify with ERT tests in `test/neoment-events-test.el`, next to `neoment-power-levels-normalize-*`: an explicit integer, a string level, an absent key (50), and an invalid value (50).
- [x] 1.2 In `neoment-room--fetch-power-levels` (`neoment-room.el`), make the `404` branch store the plist with `:state-default 0` (design: "`state_default` resolved at parse time"). Verify by extending `neoment-room-fetch-power-levels-404` in `test/neoment-room-test.el` to assert `:state-default` 0.
- [x] 1.3 Add `neoment-room-can-send-state-p (room event-type)` to `neoment-client.el`. Share the user-level lookup with `neoment-room-can-send-p` through a helper, and use 50 when the plist has no `:state-default`. Verify with ERT tests for every scenario of the "Space management permission" requirement: default moderator, explicit `events["m.space.child"]`, admin, unknown levels, the 404 plist, and a v12 creator. Also run the existing `neoment-room-can-send-p` tests, which must still pass unchanged.
- [x] 1.4 In `neoment-storage.el`, write `state_default` in `neoment-storage--power-levels-to-json`. On load, treat a `power_levels` object without a `state_default` key as unknown. Update the comment there. Verify with ERT cache round-trip tests in `test/neoment-sync-test.el`: a saved-and-loaded room keeps `:state-default`, a cached object without `state_default` loads with nil power levels, and `{state_default: 0}` loads as known with 0.

## 2. `m.space.child` removal

- [x] 2.1 Add `neoment-room-remove-space-child (room child-id)` to `neoment-client.el`. It removes the id from `space-rooms` and clears the client's space cache. Verify with an ERT test that `neoment-room-space` of the child is nil after the removal.
- [x] 2.2 In the `m.space.child` branch of `neoment-events-handle`, outside history, add the child when the content has a non-empty list `via`, and remove it otherwise. Return non-nil when `space_rooms` changed. Verify with ERT tests in `test/neoment-events-test.el` for the four scenarios of the "Space children" requirement in `specs/matrix-events` (add, `{}` removes, `{"suggested":true}` removes, a removal in history is ignored), and check that the existing tests at the `m.space.child` call sites still pass.
- [x] 2.3 Verify with an ERT test in `test/neoment-rooms-test.el` that after a sync-style `m.space.child` removal, the room list rendering no longer shows the child under its space.

## 3. Space buffer plumbing

- [x] 3.1 Add `neoment-api-send-state (room-id type state-key content callback)` to `neoment-http.el`, mirroring `neoment-api-send-event`. Make sure empty content is sent as the JSON object `{}`. Verify with an ERT test using the HTTP stub (`neoment-test-with-http`) that the method is `put`, the path is `/_matrix/client/v3/rooms/!sp%3As/state/m.space.child/!r%3As`, the body is `{}` for nil content, and that `:ok` gets the event id.
- [x] 3.2 In `neoment-space.el`, `(require 'neoment-room)`. Make `neoment-space--tree` record `:parent` and `:content` (the `children_state` entry's raw content) on each item, both nil for the root. Verify by extending `neoment-space-render-layout`, or with a new test on `neoment-space-test-hierarchy`, that `!geral:s` has parent `!sp:s` and content `((via "s"))`, that `!x:s` has parent `!sub:s`, and that the root has nil for both.
- [x] 3.3 Make `neoment-space-open` and `neoment-space-reload` call `neoment-room--fetch-power-levels` for the space when `neoment-has-room` knows it. Verify with ERT tests that opening `!sp:s` with unknown levels sends `GET …/state/m.room.power_levels/`, and that known levels send no such request.

## 4. Add a room (`a`)

- [x] 4.1 Add `neoment-space--add-candidates (space-id rooms)`. It returns the member rooms minus the space and minus ids in the root's `children_state` and in the local `space_rooms`, sorted by activity. Verify with ERT tests for the "Add candidates" scenarios: an existing child excluded, a joined sub-space offered, a DM offered, and no candidates (message shown, picker not called).
- [x] 4.2 Add `neoment-space-add-room` and bind it to `a`. It checks the permission, shows the no-candidates message, picks with `Add room to space:`, sends with `via` set to `(neoment-api-server-name)`, and on success shows the message and reloads a live buffer. Verify with ERT tests that stub `neoment-rooms-pick` and HTTP: the "Room added" request and message, "Server refuses" (error shown, no hierarchy refetch), and "No permission" (no picker call, no request).
- [x] 4.3 Add the `a` row (`neoment-space-add-room`) to the Spaces keys table in `README.md`, with the Room info column empty. Add one sentence saying that adding, removing and toggling suggested need the space-management permission. Verify that the docstring appears under `?` (`describe-mode`).

## 5. Remove a room (`d`)

- [x] 5.1 Add `neoment-space-remove-room` and bind it to `d`. It handles no item and the root item, checks the permission on `:parent`, confirms with `read-multiple-choice` `Remove <room> from <parent>?` (Remove/Cancel), sends `{}`, and on success calls `neoment-room-remove-space-child` on a known parent, shows the message and reloads. Verify with ERT tests that stub `read-multiple-choice` and HTTP for every "Remove a room from a space" scenario: direct child, nested child targets `!sub:s`, cancel, root line, not on an item, no permission in the parent, and server refuses.
- [x] 5.2 Add the `d` row (`neoment-space-remove-room`) to the README keys table, and check `describe-mode` as in 4.3.

## 6. Suggested rooms (`s`)

- [x] 6.1 Pass each line's child content to `neoment-space--room-line`, and add a `Suggested` bubble after the `Joined` bubble when `suggested` is `t`. Never add it on the root line. Verify with ERT render tests: a fixture child with `"suggested":true` shows `Suggested` before its name; a child with `false` or no key shows none; the root never shows it; and the existing `neoment-space-render-layout` expectations stay unchanged.
- [x] 6.2 Add `neoment-space-toggle-suggested` and bind it to `s`. It handles no item and the root item, checks the permission on `:parent`, copies `:content` with `suggested` flipped (`t` / `:false`), fills `via` with `(neoment-api-server-name)` when it is missing or empty, sends through `neoment-api-send-state`, and on success shows the message and reloads. Verify with ERT tests that stub HTTP for every "Toggle a suggested room" scenario (mark, unmark keeping `order`, root line, not on an item, no permission, server refuses), plus one where the content has no `via` and the body gets `["s"]`.
- [x] 6.3 Add the `s` row (`neoment-space-toggle-suggested`) to the README keys table, and check `describe-mode` as in 4.3.

## 7. Integration checks

- [x] 7.1 Run `make compile`, `make lint` and `make test`, and verify all three pass with no new warnings.
- [ ] 7.2 Against a real homeserver, with a space where the user is admin and one where they are not, verify: `a` adds a room and it appears in the reloaded tree and in the room list under the space after sync; `a` can add a DM; `d` on a direct and on a nested child removes it; `s` marks a room as suggested, its badge appears after reload, and another client (such as Element) shows it as suggested, and `s` again unmarks it; in the non-admin space, `a`, `d` and `s` show `You do not have permission to manage rooms in this space` without prompting; another client's removal of a child disappears from the room list without a restart.

## 8. Review fixes

- [x] 8.1 Store the `m.room.create` `content.type` on the room (`room-type`), from sync state and from the create event fetched on open, and save it in the cache as `room_type`; a cache without the key refetches the create event. Make `neoment-room-is-space` true for type `m.space` or a non-empty `space_rooms`, and use it in the room list sections, icons, space tree, pickers and room info. Verify with ERT tests: an empty typed space is still in the Spaces section; the create event sets the type (not from history); the cache round-trip keeps it; an older cache keeps the children fallback.
- [x] 8.2 Exclude from the add candidates every space whose subtree contains the buffer's space (walk upward with a visited set), and add a visited set to `neoment-rooms--space-lines`. Verify with ERT tests for ancestors, an existing cycle, and the room list tree of two spaces listing each other.
- [x] 8.3 Build the add exclusion only from the hierarchy root's `children_state`. Verify that a stale local child is a candidate.
- [x] 8.4 Verify with ERT tests that removal schedules a room list refresh, and that after the reload point is on the next item, or on the last line when the removed item was last.
- [x] 8.5 Drop nil-valued keys from the toggled content. Verify that `{"via":["s"],"order":null}` is sent as `{"via":["s"],"suggested":true}`.
- [x] 8.6 Clear the space cache in `neoment-room-add-space-child` and `neoment-room-remove-space-child` only when the list changed.

## Workflow follow-up

- Archive the change after review. This syncs the `spaces` and `matrix-events` deltas into `openspec/specs/`.
