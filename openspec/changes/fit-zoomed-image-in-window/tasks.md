# Tasks

## 1. Image size from the usable height

- [x] 1.1 Rename `neoment-media--avatar-reserved-lines` to `neoment-media--reserved-lines` (value 3, docstring covering both uses) and update `neoment-media-avatar-size`; verify `neoment-media-avatar-size` tests still pass unchanged
- [x] 1.2 Add a helper returning the effective scroll margin in lines of a window (`scroll-margin` limited by `maximum-scroll-margin` times the body lines, 0 for non-numbers), and a helper returning the usable height in pixels (`max line (- body (* (+ reserved (* 2 margin)) line))`); verify with a new ERT test for the "Inline image usable height" scenarios (600/20/0 → 540, margin 2 → 460, body 50 → 20)
- [x] 1.3 Change `neoment-media-image-size` to use `fraction * usable-height` instead of `window-pixel-height`, and update its docstring; update `neoment-media-image-size` and `neoment-media-video-thumbnail-without-size` tests to stub `window-body-height`/`frame-char-height` (e.g. body 1060, line 20) instead of `window-pixel-height`, and add a case showing a zoomed size is smaller than the window body; verify `make test` passes
- [x] 1.4 Update the docstrings of `neoment-media-image-default-height`, `neoment-media--min-height`, `neoment-media--max-height` and `neoment-room--image-heights` to say "usable height"; verify `make compile lint` passes

## 2. Show the whole image after a resize

- [x] 2.1 Add a helper that, in the selected window when it shows the current buffer, leaves the window alone if KEY's image is fully visible (`pos-visible-in-window-p` with PARTIALLY, no clipping) and otherwise sets the window start to the header line start moved back by the effective scroll margin (not before `point-min`), without moving point; verify with ERT tests that stub `pos-visible-in-window-p`: clipped image → window start at the header line, point unchanged on header and on image line; fully visible → window start unchanged; scroll margin 2 → start two lines above the header
- [x] 2.2 Call the helper from `neoment-room-toggle-image-zoom` (both directions) and from `neoment-media--resize` after a successful refresh (not when the limit message is shown); extend `neoment-media-image-zoom` and `neoment-media-image-enlarge-shrink` tests to check the window start after `z` and `+` on a clipped image and that point did not move; verify `make test` passes
- [x] 2.3 Check that a re-render (`neoment-room-render-buffer`) after a zoom keeps the header line at the window start; verify with an ERT test that zooms, renders, and compares `window-start`

## 3. Docs and integration

- [x] 3.1 Update `README.md` rows for `z` and `+`/`-` to say the sizes are of the window's usable height (body minus a few lines) and that the window scrolls to show the whole image; verify the rows read correctly
- [ ] 3.2 Manual check in a GUI Emacs (with and without Evil, with `scroll-margin` 0 and 3): `z` on a header near the window bottom shows the whole image with the header at the top; `j`/`k` between header and image line keep it fully visible; `+` at the limit says `Image is at its maximum size`; verify by observation
- [x] 3.3 Run `openspec validate fit-zoomed-image-in-window --strict` and `make all`; verify both succeed
