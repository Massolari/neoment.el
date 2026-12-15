# Design

## Context

See proposal.md - Why. Relevant current code (`neoment-media.el`):

- `neoment-media-image-size` computes `max-h` as `fraction * (window-pixel-height window)`. `window-pixel-height` includes the mode line, header line and tab line, so a fraction of 1.0 is always taller than the text area.
- `neoment-media-avatar-size` already does the right thing for avatars: `(max line (- (window-body-height window t) (* neoment-media--avatar-reserved-lines line)))` with `line = frame-char-height`.
- The per-message fraction lives in `neoment-room--image-heights` and is clamped to `[neoment-media--min-height, neoment-media--max-height]` = `[0.05, 1.0]` by `neoment-media--set-image-fraction`. `+` stops at 1.0, which is the "maximum size".
- `neoment-room-toggle-image-zoom` and `neoment-media--resize` change the fraction and call `neoment-media--refresh-image`, which swaps the `display` property in place (the buffer text and point do not change). The image is one `" "` character on its own line, right after the header line.
- `neoment-room-render-buffer` anchors window starts by message key and offset, so a window start on a header line survives re-renders.
- Emacs cannot show part of a tall line with plain `line-move` (no vscroll without `try-vscroll`, and Evil never passes it), so the only reliable way to show a whole image is to make it fit and put its line inside the window.

## Goals / Non-Goals

**Goals:**
- A zoomed image (and one at the `+` limit) always fits in the window body together with its header line, the line after it and the scroll margins.
- After `z`/`+`/`-`, the whole image is visible without any further key.
- Works with Evil and `scroll-margin` > 0, keyboard only.

**Non-Goals:**
- Pixel/vscroll navigation through tall images.
- Following later window resizes or `text-scale` changes on their own (the size is computed when the image is created or refreshed, as today).
- Changing avatars in the room info or space buffers (beyond sharing the constant).

## Decisions

1. **Fractions measure the usable height.** `neoment-media-image-size` computes a usable height `H = max(line, body - (3 + 2m) * line)` where `body = (window-body-height window t)`, `line = (frame-char-height (window-frame window))` and `m` is the effective scroll margin in lines, then `max-h = fraction * H`. Every size (default, resized, zoomed) uses this one base, so `+`'s upper limit (1.0) is the usable height by construction, and the stored fractions and min/max constants stay as they are.
   - Alternative: keep `fraction * body` and only cap it at `H`. Rejected: the top `+` steps (0.8 → 1.0) could be capped to the same pixel height, so `+` would report success with no visible change.
   - Trade-off: the default 20% becomes 20% of `H`, slightly smaller than before. Accepted; it is still "20% of the window" in spirit and keeps one rule.
2. **Reserved lines.** Rename `neoment-media--avatar-reserved-lines` to a shared `neoment-media--reserved-lines` (3, same value: line above, line after, one spare), and use it in both functions. The avatar function keeps its current behavior (no scroll-margin term), so the room-info and space specs do not change.
3. **Effective scroll margin.** `m = (min scroll-margin (truncate (* maximum-scroll-margin (window-body-height window))))`, clamped at 0 when either is not a number. It is reserved at the top and bottom (`2m`) because redisplay keeps point's row out of both margins; without it, placing the header at the top would make redisplay move the start (or point) again.
4. **Scroll after a resize.** A new helper, called by `neoment-room-toggle-image-zoom` and `neoment-media--resize` after `neoment-media--refresh-image`, works on the selected window when it shows the current buffer:
   - Find the image position with `neoment-room--image-position`. If `(pos-visible-in-window-p pos window t)` returns non-nil with no partial clipping (the result has two elements, or the RTOP/RBOT values are 0), do nothing.
   - Otherwise take the header line start (the line before the image line), move back `m` lines (stopping at `point-min`), and `set-window-start` there with NOFORCE nil. Point is not touched: it is on the header line (row `m`) or the image line (row `m+1`), both outside the margins because the image fits by decision 1.
   - `pos-visible-in-window-p` lays out from the current window start with the new `display` property, so no forced redisplay is needed. If it turns out to report stale geometry in practice, call it after `(redisplay t)`; this is an implementation detail and does not change the behavior.
   - Alternative: always put the header at the top after `z`. Rejected for `-` and zoom-out, where jumping the view is needless; scrolling only when the image is clipped covers the zoom-in case and leaves visible images alone.
5. **Window used for sizing vs. scrolling.** Sizing keeps using `neoment-media--image-window` (prefers a GUI window of the buffer). Scrolling only affects the selected window, which is where the user pressed the key. When they differ (rare: two windows on the same room), the size is that of the GUI window, as today.

## Risks / Trade-offs

- [Variable-height lines (larger header face, `line-spacing`) make `frame-char-height` an underestimate] → The spare reserved line absorbs small differences; `+` can still be used to shrink.
- [Tests run in batch without real image display, so `pos-visible-in-window-p` cannot see image heights] → Tests stub `pos-visible-in-window-p` and `window-body-height`/`frame-char-height`, and check the computed sizes and the resulting `window-start`/point.
- [Existing tests stub `window-pixel-height` to get 200/1000 px limits] → Update them to stub `window-body-height` and `frame-char-height` so the expected numbers still come out (e.g. body 1060, line 20 → usable 1000).
