# Tasks

## 1. Avatar URL selection

- [ ] 1.1 Add `neoment-space--avatar-url (space-id rooms)` in `neoment-space.el`. It returns the hierarchy root entry's non-empty `avatar_url`, or else the local space room's `neoment-room-avatar-url`, or nil (design decision 2). Verify with a new ERT test in `test/neoment-space-info-test.el` that covers the root `avatar_url`, the local fallback, and no avatar at all.

## 2. Avatar display in the space buffer

- [ ] 2.1 Add the buffer-local `neoment-space--avatar` and a `neoment-space--show-avatar (mxc file)` function. It inserts `(propertize " " 'display image 'neoment-space-avatar t)` plus a newline at the start of line 2, inside `save-excursion`/`inhibit-read-only`, with the image capped at 16×8 characters. It does nothing when the buffer is dead, when `mxc` is not `neoment-space--avatar`, when an avatar is already present, or when `create-image` fails (design decision 3). Verify with an ERT test that a stubbed `create-image` result appears on line 2, that a second call does not add another, and that a stale mxc is ignored.
- [ ] 2.2 In `neoment-space-reload`, after `neoment-space--insert`, set `neoment-space--avatar`. When the buffer has a window on a graphical frame and `neoment-events-mxc-p` accepts the URL, call `neoment-media-image-file` and pass `:ok` results to `neoment-space--show-avatar`. Verify with ERT tests that stub the request, `neoment-media-image-file`, `get-buffer-window`/`display-graphic-p` and `create-image`. They must cover: download and display for `mxc://s/av`; no download for `https://evil/x.png`; no download in a terminal frame; no avatar line on an `:error` result. In each case the lines of the existing layout must stay the same apart from the avatar line.
- [ ] 2.3 Make `neoment-space--insert` subtract 1 from the saved line when text with `neoment-space-avatar` comes before point (design decision 5). Verify with an ERT test that reloads twice with a cached (synchronous) avatar and checks that point stays on the same `neoment-space-item` and that the buffer shows exactly one avatar.
- [ ] 2.4 Update the Spaces section of `README.md` to say the space buffer shows the space avatar in graphical frames. Check the wording against the spec.

## 3. Open and zoom keys

- [ ] 3.1 Add `neoment-space-open-avatar` and bind it to `o` in `neoment-space-mode-map` (design decision 6). Verify with ERT tests: with `mxc://s/av` and stubbed `neoment-media-download`, the handler receives the file, `:origin 'avatar` and `:mxc-url "mxc://s/av"`; with no avatar, `No avatar image to open` is shown; a download error shows `Error fetching attachment: <e>`.
- [ ] 3.2 Add `neoment-space--avatar-zoomed`, `neoment-space--avatar-file` and `neoment-space-toggle-avatar-zoom`, and bind it to `z` (design decision 7). Verify with ERT tests using a stubbed `create-image`: each `z` changes `:max-width`/`:max-height` between 16×8 characters and the window body size; exactly one `neoment-space-avatar` remains; point stays on its item; with no avatar shown, `No avatar image to zoom` is shown.
- [ ] 3.3 Fill the Space buffer column of the `o` / `z` row in the README keys table with `neoment-space-open-avatar` / `neoment-space-toggle-avatar-zoom`, and check that the docstrings appear in `describe-mode` (`?`).

## 4. Integration checks

- [ ] 4.1 Run `make compile`, `make lint` and `make test`, and verify all three pass with no new warnings.
- [ ] 4.2 Open a space that has an avatar in a GUI Emacs, and in `emacs -nw`. Verify: the avatar appears under the title in the GUI; the terminal layout is unchanged; `g` keeps exactly one avatar and keeps point on the same item; `o` opens the avatar in both frames; `z` zooms in and out in the GUI and reports `No avatar image to zoom` in the terminal.

## Workflow follow-up

- Archive the change after review, which syncs the `spaces` delta into `openspec/specs/spaces/spec.md`.
