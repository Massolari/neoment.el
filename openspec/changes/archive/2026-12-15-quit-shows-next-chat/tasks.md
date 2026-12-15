# Tasks

## 1. Choose the next room buffer

- [x] 1.1 Add a helper in `neoment-room.el` (e.g. `neoment-room--next-buffer`) that collects, in `buffer-list` order, the live buffers in `neoment-room-mode` with a nil `neoment--thread-root-id` other than the current buffer, and returns the first with no window on the selected frame, else the first of them, else nil. Verify with ERT tests in `test/neoment-room-test.el` covering: most recent room wins, rooms shown in another window are skipped when a hidden one exists, the most recent room is returned when every room is shown, thread buffers are never returned, nil when only the current room is open.

## 2. Show it after `q`

- [x] 2.1 Change `neoment-room-quit` so that, in a room buffer (nil `neoment--thread-root-id`), it picks the candidate with the helper and the selected window before killing, kills the buffer, and then, when the buffer is dead, the window is live and a candidate exists, selects that window and calls `neoment-room-open` with the candidate's room id. In a thread buffer it only kills the buffer. Update its docstring. Verify with ERT tests (using `save-window-excursion` and `neoment-room--setup-buffer`, stubbing network calls as the existing tests do) for the spec scenarios: quit shows another open room, quit skips rooms shown in other windows, quit when every other room is shown elsewhere shows the most recent one, quit the last room buffer leaves Emacs's choice, quit in a thread buffer leaves Emacs's choice, and plain `kill-buffer` of a room buffer does not show another room.
- [x] 2.2 Update the room buffer key table row for `q` in `README.md` (line with `neoment-room-quit`) to say it shows another open room afterwards, and verify the row renders as a two-column table row.

## 3. Integration checks

- [x] 3.1 Run `make compile lint test` and verify all three pass with no new warnings.
- [x] 3.2 Run `openspec validate quit-shows-next-chat --strict` and verify it passes.
