# Tasks

## 1. Shared helper

- [x] 1.1 Add `neoment-rooms-open-room-when-free (room-id &optional is-space name)` to `neoment-rooms.el` after `neoment-rooms-open-room`, per design.md; add a sentence to the `neoment-rooms-open-room` docstring pointing server-reply callers to it. Verify with `make compile`.
- [x] 1.2 Add tests in `test/neoment-rooms-test.el` (next to `neoment-rooms-open-room-is-space`): with `active-minibuffer-window` stubbed non-nil, neither `neoment-room-open` nor `neoment-space-open` is called, the selected window is unchanged, and `<name> not opened: minibuffer is busy; open it from the room list` is shown (with NAME given, and falling back to the display name / room id); with it nil, the room or space opens as `neoment-rooms-open-room` would. Verify with `make test`.

## 2. Space and room creation

- [x] 2.1 Use the helper in `neoment-create-space` (name: the space name) and in `neoment-space-create-subspace` (name: the subspace name) in `neoment-space.el`. Verify with `make test`.
- [x] 2.2 Use the helper in both paths of the `neoment-space-create-room` `:on-created` callback (`neoment-space.el`) and in `neoment-create--send` (`neoment-create.el`), passing the room name. Verify with `make test`.
- [x] 2.3 Add tests in `test/neoment-space-info-test.el` beside `neoment-space-create-success` and `neoment-space-create-subspace-added`: minibuffer active → `Created space Emacs` and `Emacs not opened: minibuffer is busy; open it from the room list` shown, no space buffer opened, no error; minibuffer inactive → the space buffer of `!new:s` opens (existing assertions). Same pair for subspace creation (parent still reloaded). Verify with `make test`.
- [x] 2.4 Add a minibuffer-active test for `neoment-create-room` in `test/neoment-create-test.el` beside `neoment-create-room-end-to-end`: `Project X not opened: ...` shown and no room opened. Verify with `make test`.

## 3. Joins and DMs

- [x] 3.1 Use the helper in `neoment-join` (`neoment-room.el`): the DM `createRoom` callback (name: the user id) and the room `join` callback (name: the target). Leave the "existing DM" and "already joined" branches on `neoment-rooms-open-room`. Verify with `make test`.
- [x] 3.2 Use the helper in `neoment-rooms--join` and the `?j` branch of `neoment-rooms--handle-invite` (`neoment-rooms.el`), computing the name with `neoment-room-display-name` before `on-joined` runs. Verify with `make test`.
- [x] 3.3 Add tests in `test/neoment-actions-test.el` beside `neoment-actions-join`: DM creation with the minibuffer active shows `Created DM with @carol:s` and `@carol:s not opened: ...` and opens nothing; with it inactive, `!new:s` opens (existing assertion); a room join with the minibuffer active opens nothing and names the target. Verify with `make test`.
- [x] 3.4 Add a test in `test/neoment-preview-test.el` beside `neoment-preview-join`: joining from a preview with the minibuffer active kills the preview buffer, opens no room and shows the not-opened message. Verify with `make test`.

## 4. Previews

- [x] 4.1 Use the helper in the room-summary callback of `neoment-preview--load-room` (`neoment-preview.el`) for the space branch and the already-joined branch (name: the alias when known, else the target). The already-member branch before the request also runs from the alias-resolution reply, so it uses the helper too. Show `Room <target> already joined. Opening...` only when the room opened. Add tests with the minibuffer active for the space branch, the already-joined summary branch and an alias resolving to a joined room. Verify with `make test`.
- [x] 4.2 Thread an optional name through `neoment-rooms-join-or-open` and `neoment-rooms--join`; `neoment-rooms-join-or-knock` and `neoment-space-enter` pass the alias. Add minibuffer-active tests for both `neoment-space-create-room` paths and the invite `?j` branch. Verify with `make test`.

## 5. Integration

- [x] 5.1 Run `make compile lint test` and confirm all pass; `grep -n "neoment-rooms-open-room" *.el` shows only synchronous callers outside the helper.
