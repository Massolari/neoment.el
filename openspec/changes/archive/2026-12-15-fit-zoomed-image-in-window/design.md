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

1. **Fractions measure the usable height.** `neoment-media-image-size` computes a usable height `H = max(line, body - (3 + 2m) * line)` where `body = (window-body-height window t)`, `line = (window-default-line-height window)` (the default font height plus any `line-spacing`, the unit redisplay uses for the scroll margin) and `m` is the effective scroll margin in lines, then `max-h = fraction * H`. Every size (default, resized, zoomed) uses this one base, so `+`'s upper limit (1.0) is the usable height by construction, and the stored fractions and min/max constants stay as they are.
   - Alternative: keep `fraction * body` and only cap it at `H`. Rejected: the top `+` steps (0.8 → 1.0) could be capped to the same pixel height, so `+` would report success with no visible change.
   - Trade-off: the default 20% becomes 20% of `H`, slightly smaller than before. Accepted; it is still "20% of the window" in spirit and keeps one rule.
2. **Reserved lines.** Rename `neoment-media--avatar-reserved-lines` to a shared `neoment-media--reserved-lines` (3, same value: line above, line after, one spare), and use it in both functions. The avatar function keeps its current behavior (no scroll-margin term), so the room-info and space specs do not change.
3. **Effective scroll margin.** Mirror `window_scroll_margin` in `window.c`: with `lines = body / line`, `ratio` = `maximum-scroll-margin` clamped to 0.0–0.5 when it is a float and 0.25 otherwise, `m = max(0, min(scroll-margin, (lines - 1) / 2, truncate(lines * ratio)))` when `scroll-margin` is a positive integer, else 0. It is reserved at the top and bottom (`2m`) because redisplay keeps point's row out of both margins; without it, placing the header at the top would make redisplay move the start (or point) again.
4. **Scroll after a resize.** A new helper, called by `neoment-room-toggle-image-zoom` and `neoment-media--resize` after `neoment-media--refresh-image`, works on the selected window when it shows the current buffer:
   - Find the image position with `neoment-room--image-position`. If `(pos-visible-in-window-p pos window t)` returns non-nil with no partial clipping (the result has two elements, or the RTOP/RBOT values are 0), do nothing.
   - Otherwise take the header line start (the line before the image line) and move back one screen line at a time with `vertical-motion`, measuring the pixel height from the candidate start to the header with `window-text-pixel-size`, until it is at least `m * line` pixels (stopping at `point-min`). Logical lines (`forward-line`) are wrong here: room buffers use `visual-line-mode` and earlier messages can hold inline images, so one logical line can be many rows tall, and redisplay measures the margin in pixels.
   - The room for that step is the body height minus the bottom margin and the height of the header and image lines. When a step would exceed it (a tall image right above), the start is that tall line and its top `height - m * line` pixels are hidden with `(set-window-vscroll window vscroll t t)` (PRESERVE-VSCROLL-P, Emacs 29.1), so the header is exactly `m * line` pixels below the top. Otherwise vscroll is reset to 0.
   - `set-window-start` with NOFORCE nil. Point is not touched: it is on the header line (just below the top margin) or the image line, both outside the margins because the image fits by decision 1.
   - `pos-visible-in-window-p` lays out from the current window start with the new `display` property, so no forced redisplay is needed. If it turns out to report stale geometry in practice, call it after `(redisplay t)`; this is an implementation detail and does not change the behavior.
   - Alternative: always put the header at the top after `z`. Rejected for `-` and zoom-out, where jumping the view is needless; scrolling only when the image is clipped covers the zoom-in case and leaves visible images alone.
5. **Window used for sizing vs. scrolling.** Sizing keeps using `neoment-media--image-window` (prefers a GUI window of the buffer). Scrolling only affects the selected window, which is where the user pressed the key. When they differ (rare: two windows on the same room), the size is that of the GUI window, as today.

## Risks / Trade-offs

- [Variable-height lines (larger header face) make the default line height an underestimate] → The spare reserved line absorbs small differences; `+` can still be used to shrink. `line-spacing` is included in the line height.
- [With a positive `scroll-margin` and a tall image right above the header, moving point back onto the header after the zoom (`k`/`previous-line`) makes redisplay itself scroll the header out of the top margin, dropping the vscroll and clipping the zoomed image] → This is Emacs's own margin handling of point motion, outside the zoom command; `z` again or `+`/`-` shows the image again. Motion from the header to the image line keeps it whole.
- [Tests run in batch without real image display, so `pos-visible-in-window-p` cannot see image heights] → Tests stub `pos-visible-in-window-p`, `window-body-height` and the line height, and check the computed sizes and the resulting `window-start`/point. In batch every screen line is one pixel, so the window-start search is tested with a line height of 1, a really wrapped line, and a `window-text-pixel-size` wrapper that makes a marked line tall.
- [Existing tests stub `window-pixel-height` to get 200/1000 px limits] → Update them to stub `window-body-height` and the line height so the expected numbers still come out (e.g. body 1060, line 20 → usable 1000).
