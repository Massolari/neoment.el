# Design

## Context

Two functions build the avatar image with the same size rule (see proposal.md - Why):

- `neoment-room-info--show-avatar` (`neoment-room-info.el`): inline `create-image` with `:max-width`/`:max-height` = `window-body-width`/`window-body-height` (pixels) when `neoment-room-info--avatar-zoomed`, else 16×8 characters. `z` toggles the flag and re-renders the buffer, which calls this again.
- `neoment-space--avatar-image` (`neoment-space.el`): the same rule, but it accepts a buffer with no window (then the 16×8 size is used). `z` builds a new image and swaps the `display` property in place.

Both files already `(require 'neoment-media)`, which holds the other image sizing code (`neoment-media-image-size`).

## Goals / Non-Goals

**Goals:**
- One shared function returns the avatar max size for a window and a zoom flag; both callers use it.
- The zoomed height leaves three lines free so the title and the line after the avatar fit in the window with it.

**Non-Goals:**
- No `window-size-change-functions` hook or other recompute on resize (owner decision in the issue).
- No change to the unzoomed 16×8 size, to how `z` works in either buffer, or to inline message images (`neoment-media-image-size`).

## Decisions

- **Helper `neoment-media-avatar-size (window zoomed)` in `neoment-media.el`**, returning `(MAX-WIDTH . MAX-HEIGHT)` in pixels. When WINDOW is non-nil and ZOOMED is non-nil: width = `(window-body-width window t)`, height = `(max line (- (window-body-height window t) (* neoment-media--avatar-reserved-lines line)))` with `line` = `(frame-char-height (window-frame window))`. Otherwise: `(* 16 (frame-char-width))` × `(* 8 (frame-char-height))`, exactly as today. Callers keep their own `create-image`/`ignore-errors`, so their nil handling does not change.
  - Alternative: a helper that also creates the image. Rejected: room-info and space differ in how they treat a missing window, and returning just the size is easy to unit test without images.
  - Alternative: put it in one of the two files. Rejected: space would have to require room-info (or the reverse); `neoment-media.el` is already a shared dependency of both.
- **`neoment-media--avatar-reserved-lines` = 3** (a `defconst`). Two lines cover the title above and the line below the avatar; the third absorbs a partial line from pixel rounding and line spacing, so the next line is fully visible rather than cut. A line is the frame's character height, the same unit the 16×8 size already uses.
- **Floor of one line** so a very short window never gives a zero or negative `:max-height` (which `create-image` would reject or render as nothing).
- **The unzoomed branch uses the selected frame's char size**, as the current code does, to keep this change behavior-neutral outside the zoomed case.

## Risks / Trade-offs

- [The image no longer fills the window when zoomed] → Intended: it loses three lines of height; width is unchanged, so wide avatars are not affected.
- [A resize after zooming leaves a stale size] → Accepted by the owner; pressing `z` twice re-sizes it.
- [Faces with a larger font than the default (e.g. the title face) make "three lines" of default height slightly short] → The third line is slack for this; the title is one line in both buffers.
