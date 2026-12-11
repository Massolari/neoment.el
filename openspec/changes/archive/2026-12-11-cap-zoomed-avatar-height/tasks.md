# Tasks

## 1. Shared avatar size helper

- [x] 1.1 Add `neoment-media--avatar-reserved-lines` (defconst, 3) and `neoment-media-avatar-size (window zoomed)` to `neoment-media.el` near `neoment-media-image-size`, as described in design.md (zoomed: body width × max(one line, body height − 3 lines); otherwise 16×8 characters); verify `make compile` passes with no warnings
- [x] 1.2 Add an ERT test in `test/neoment-media-test.el` (stub `window-body-width`, `window-body-height`, `frame-char-width`, `frame-char-height` with `cl-letf`) covering: zoomed cap = body height − 3 lines and width = body width; one-line floor when the body is ≤ 3 lines tall; unzoomed and nil-window return 16×8; verify it passes with `make test`

## 2. Use the helper in room info and space buffers

- [x] 2.1 Make `neoment-room-info--show-avatar` in `neoment-room-info.el` pass the helper's `(car size)`/`(cdr size)` as `:max-width`/`:max-height` (still nothing when the buffer has no window); verify `make compile` passes
- [x] 2.2 Make `neoment-space--avatar-image` in `neoment-space.el` call the helper with its window (nil allowed) and ZOOMED; verify `make compile` passes
- [x] 2.3 Update `neoment-space-toggle-avatar-zoom` in `test/neoment-space-info-test.el` so the expected zoomed size is the body width and the body height minus three `frame-char-height` lines; verify it passes with `make test`
- [x] 2.4 Add a room-info zoom test in `test/neoment-space-info-test.el` (GUI stubbed, `neoment-media-image-file` calling back with a file, `create-image` recording its args) checking that after `neoment-room-info-toggle-avatar-zoom` the image's `:max-height` is the body height minus three lines; verify it passes with `make test`

## 3. Final check

- [x] 3.1 Run `make compile lint test` and verify all pass
