# Tasks

## 1. Hide superseded rooms

- [x] 1.1 Add the `boolean` defcustom `neoment-rooms-show-superseded-rooms` (default nil) to `neoment-config.el` next to `neoment-rooms-room-title-format`, and add it to the README options table. Verify `make lint` passes.
- [x] 1.2 Add `neoment-rooms--superseded-p` and `neoment-rooms--hidden-p` to `neoment-rooms.el` (see design, "Predicate"). Verify with tests in `test/neoment-rooms-test.el`: replacement joined → superseded; replacement known but not joined → not; replacement unknown to the client → not; tombstone without `:replacement-room` → not; tombstone naming the room itself → not; no tombstone → not; option non-nil → not hidden.
- [x] 1.3 In `neoment-rooms--classify`, skip hidden member rooms after the Buffers test. Verify with tests using `neoment-rooms-test-lines`: the old room is not listed and `Rooms (1)` counts only the new room; a not-joined replacement keeps the old room listed; a favourite superseded room leaves Favorites and its count; an open superseded room stays under Buffers; an unread superseded room shows no line or badge; setting the room's tombstone and then the user's membership of the replacement, followed by a new render, drops the old room (the "joined later" scenario).
- [x] 1.4 In `neoment-rooms--space-lines`, skip hidden children. Verify with a test modeled on `neoment-rooms-spaces-tree`: an expanded space with both the old and new room as children shows only the new room, and with the option non-nil shows both.

## 2. Toggle key

- [x] 2.1 Add the interactive command `neoment-rooms-toggle-superseded` (flip the option, message `Superseded rooms shown` / `Superseded rooms hidden` through `neoment-notify--message`, `neoment-rooms-refresh`) and bind `U` in `neoment-rooms-mode-map`. Verify with tests: `U` is bound to the command in `neoment-rooms-mode-map`; in a room list buffer, calling it twice shows each message in turn and the old room appears, then disappears; with point on the old room line, toggling to hidden leaves point on the same line number; `neoment-pick-room` candidates still include the hidden room.
- [x] 2.2 Add `U` → `neoment-rooms-toggle-superseded` (show or hide rooms replaced by an upgraded room you joined) to the README room list key table, and mention in the README's room upgrade text that the old room is hidden from the list once you join the new one. Verify the table row is present and the key matches the keymap.

## 3. Integration

- [x] 3.1 Run `make test` and `make lint` and verify both pass with no new warnings.
- [x] 3.2 Run `openspec validate hide-superseded-rooms --strict` and verify it passes.

## Workflow follow-up

- Archive the change after review.
