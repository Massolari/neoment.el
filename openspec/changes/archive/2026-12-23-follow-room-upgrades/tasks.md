# Tasks

## 1. Parse and store the upgrade data

- [x] 1.1 Add the `predecessor` slot to `neoment-room` and `neoment-room-predecessor-from-create-event` in `neoment-client.el`. Verify with new tests in `test/neoment-events-test.el`: a full predecessor, one without `event_id`, a missing one, a string `predecessor`, and a non-string or empty `room_id`.
- [x] 1.2 In `neoment-events-handle`, make the tombstone record `:sender` and keep `replacement_room` only when it is a non-empty string. Update the existing tombstone tests (around `test/neoment-events-test.el:685` and `:873`), and add a test for the sender and one for a non-string replacement that also renders without error.
- [x] 1.3 Set the predecessor in the `m.room.create` branch through `neoment-events--set-room-state`, ignoring history and state keys other than `""`, and return non-nil when it changed. Verify with tests for a sync create event and for a history page that is ignored.
- [x] 1.4 Make `neoment-events-apply-fetched-create` set the predecessor and return `:predecessor-changed`, and make `neoment-room--fetch-power-levels` refresh the room when that is set. Verify with a test where a fetched create event with a predecessor sets it and returns the flag.
- [x] 1.5 Add the predecessor to `neoment-rooms--state-snapshot`. Verify that the existing state-refresh tests still pass.
- [x] 1.6 Save and restore `predecessor` in `neoment-storage.el`, and require the `predecessor` key for `creators-known`. Add `"predecessor"` to the saved-fields test (`test/neoment-events-test.el` around line 4848), and add round-trip tests for the predecessor and the tombstone sender, plus an older-cache test (no key → creators unknown).

## 2. Going to an upgrade room

- [x] 2.1 Move the room branch of `neoment-join` into `neoment-room--join-or-open (target via &optional name)`, passing `via` to `neoment-api-join` and `neoment-room--offer-knock`. Verify that the existing `neoment-join` tests pass unchanged, and add a test that the `via` reaches the join request.
- [x] 2.2 Add `neoment-room--upgrade-via (room target-id sender)`. Verify with tests for the order, the removal of repeats, the limit of three member servers, and a target room id with no server part.
- [x] 2.3 Add `neoment-room-goto-replacement`. It shows the no-tombstone and no-replacement messages, opens a joined replacement, and otherwise shows `Joining <room>...` and joins through the via servers. Verify with tests for each case, stubbing the API so that the join request's `via` is checked, and so that `M_FORBIDDEN` leads to the knock offer.
- [x] 2.4 Add `neoment-room-goto-predecessor`. It shows the no-predecessor message, opens a joined predecessor, and otherwise asks Join / Preview / Cancel with `read-multiple-choice`, using the via servers for the join (`neoment-room--join-or-open`) and the preview (`neoment-preview-room`). Verify with tests stubbing `read-multiple-choice` for each choice.

## 3. Rendering and keys

- [x] 3.1 Add `neoment-room-upgrade-map` (`RET` → `neoment-room-follow-upgrade-at-point`) and the `neoment-upgrade` text property. Put them on the tombstone lines when a replacement exists and the render is not read-only, and change the last line to `Press RET here or <key> to go to the new room.` (key from `substitute-command-keys`). Update `neoment-room-render-tombstone-and-reply-placeholder` (`test/neoment-room-test.el:914`), and add tests for: `RET` on a notice line going to the replacement, `RET` on a message still composing, no keymap in a read-only render, a tombstone without replacement, and a rebound key.
- [x] 3.2 Render the predecessor line and the empty line after it at the top of a room buffer (not a thread, not read-only), as decorations with the upgrade keymap, keeping the first date separator correct. Verify with tests for the exact first lines, an empty timeline, a thread buffer, the copy filter leaving the line out, and `RET` on the line calling `neoment-room-goto-predecessor`.
- [x] 3.3 Bind `]` and `[` in `neoment-room-mode-map`, and add "Go to new room" and "Go to old room" to the Room group of `neoment-room-menu` with `:inapt-if-not` predicates. Verify with tests that the keys are bound and that the predicates follow the tombstone and predecessor state.
- [x] 3.4 Update `README.md`: add `]` and `[` rows to the room buffer key table, extend the `RET` row (on the new-room notice or the old-room line, go there), add a short paragraph on the tombstone notice and the predecessor line, add `]` and `[` to the `M` row's description of the Room group, and reword "Not supported" (following upgrades is supported, upgrading a room is not). Verify by reading the README key table against `neoment-room-mode-map`.

## 4. Review fixes

- [x] 4.1 Make `RET` at the end of the tombstone notice (`point-max`) go to the new room, reading `neoment-upgrade` with `get-pos-property`. Verify with a test pressing `RET` at `point-max`.
- [x] 4.2 Leave the predecessor lines out of the line numbers of the position-preserving re-render, and keep the column of a position that is not on a message. Verify with a test where the predecessor appears in a re-render while the cursor is at the end of the tombstone notice.
- [x] 4.3 Leave out the predecessor's empty line when the next line is empty or missing. Verify with a test of an empty tombstoned timeline.
- [x] 4.4 Leave the user's own server out of the member servers of `neoment-room--upgrade-via`. Verify with a test.
- [x] 4.5 Drop an empty cached `event_id` in `neoment-storage--predecessor-from-json`. Verify with a test.
- [x] 4.6 Reword the README paragraph on room upgrades, which a `Typing:` line may follow.

## 5. Integration

- [x] 5.1 Run `make compile lint test` in the worktree, and verify that it passes with no byte-compile warnings.
- [x] 5.2 Run `openspec validate follow-room-upgrades --strict`, and verify that it passes.
