# Tasks

## 1. Fetch the space avatar when the buffer is shown

- [x] 1.1 In `neoment-space.el`, make `neoment-space--fetch-avatar` find its window with `neoment-media--image-window` instead of `get-buffer-window`, keeping the graphical-frame and `mxc://` checks, and update its docstring to say windows on any frame count. Verify: the existing tests `neoment-space-reload-avatar-shown`, `neoment-space-reload-avatar-terminal` and `neoment-space-reload-avatar-not-mxc` still pass.
- [x] 1.2 Make `neoment-space--avatar-image` size the zoomed avatar for `(neoment-media--image-window (current-buffer))`, keeping the 16×8 fallback when there is no window. Verify: `neoment-space-show-avatar` and `neoment-space-toggle-avatar-zoom` still pass.
- [x] 1.3 Add `neoment-space--window-shown (window)`. In `(window-buffer window)`, when `neoment-space--avatar-pos` is nil, it calls `neoment-space--fetch-avatar` for that buffer. Register it in `neoment-space-mode` with `(add-hook 'window-buffer-change-functions #'neoment-space--window-shown nil t)`. Verify: a test asserts the hook is buffer-local in a fresh `neoment-space-mode` buffer.
- [x] 1.4 In `test/neoment-space-info-test.el`, add a test for "Buffer hidden while the hierarchy loads". With the `neoment-space-test-with-avatar` stubs (graphical, `(:ok "/tmp/av.png")`), switch the window to another buffer and run `neoment-space-reload` in the space buffer. Assert that `downloads` is empty and no avatar line is shown. Then show the space buffer in the window and call `neoment-space--window-shown` with that window (or run the buffer-local hook). Assert that `downloads` is `("mxc://s/av")`, exactly one avatar sits on the line after the name, and the layout matches `neoment-space-test-layout`. Verify: `make test` passes.
- [x] 1.5 Add tests for "Shown again with the avatar already present" (calling `neoment-space--window-shown` on a buffer that shows its avatar leaves the avatar count at 1) and "Shown again in a terminal frame" (with `display-graphic-p` stubbed nil, a hidden render followed by `neoment-space--window-shown` downloads nothing and shows no avatar). Verify: `make test` passes.
- [x] 1.6 Make `neoment-media-avatar-size` compute the unzoomed 16×8 size from `(window-frame window)` when WINDOW is non-nil, and from the selected frame otherwise. Verify: the test `neoment-media-avatar-size-uses-window-frame` shows the window's frame is used, and `neoment-media-avatar-size` still passes.

## 2. Integration checks

- [x] 2.1 Run `make compile lint test` and verify there are no byte-compile warnings, checkdoc or package-lint findings, or test failures.
- [x] 2.2 Run `openspec validate fetch-space-avatar-when-shown --strict` and verify it passes.

## Workflow follow-up

- Archive the change after review, syncing the `spaces` delta into `openspec/specs/spaces/spec.md`.
