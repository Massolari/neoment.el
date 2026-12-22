# Proposal

## Why

Issue #287: in the room info buffer, the active Status bubbles (Favorite, Low Priority, Direct Message) look misaligned in a GUI frame. The content's face background sticks out above and below the rounded caps. This is the same bug that #282 fixed for reaction bubbles and #283 fixed for attachment and thread bubbles in the room buffer. `neoment-room-info--status` still calls `(neoment-faces-bubble (format " %s %s " icon label) t)` with no row metrics and no window. So its caps stay glyphs from the icon font (ascent/descent 11/3), which are shorter than the default font's row (14/4).

## What Changes

- The "measure the row, then wrap the content in caps" helper that #283 added to the room buffer (`neoment-room--bubble` and `neoment-room--measure-window`) moves to `neoment-faces.el`, so the room buffer and the room info buffer share one implementation. The room buffer callers switch to it, and their behaviour does not change.
- `neoment-room-info--status` builds its active bubble with the shared helper. The bubble content, icon included, and the `[x] toggle` hint on the same row are measured in the window that shows the room info buffer. In GUI frames with SVG support, the caps become one-column SVG images that span the whole row.
- The room info render finds its window, and the frame used for the bubble edges, in any frame, as the room buffer does. Today it only looks in the selected frame.
- A room info buffer rendered while no window showed it is rendered again the first time a window shows it, so its caps are measured in that window.
- A `text-scale-mode` change in the room info buffer schedules one re-render when a GUI window shows it, so the caps follow the new line height. Point stays on the same line.
- Terminal frames, frames without SVG, the inactive status lines, and the buffer text, faces and keys are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-info`: a new requirement says that the caps of the active Status bubbles span their line in GUI frames with SVG support. They are measured in the window that shows the buffer, also after the buffer is first shown and after a text-scale change.

## Impact

- `neoment-faces.el`: three new public functions, `neoment-faces-measure-window`, `neoment-faces-measured-bubble` and `neoment-faces-buffer-bubble-edges`. They are moved from `neoment-room.el`.
- `neoment-room.el`: callers of `neoment-room--bubble`, `neoment-room--measure-window` and `neoment-room--bubble-edges` (attachment bubble, thread bubble, reaction line, `neoment-room--text-scaled`, `neoment-room-render-buffer`) and `neoment-preview.el` use the shared functions. The three private functions are removed.
- `neoment-room-info.el`: `neoment-room-info--status`, `neoment-room-info-render-buffer`, `neoment-room-info-mode` (one buffer-local hook, `text-scale-mode-hook`), `neoment-room-info--show-avatar`, the tag toggle callback, and a helper that renders in the buffer's window. Rendering a hidden buffer again when it is shown is handled by the existing global `neoment-ui` window-buffer-change hook.
- Tests: `test/neoment-room-test.el` (the bubble tests follow the moved helper), `test/neoment-space-info-test.el` (room info tests).
- Bubbles in the rooms list and space buffers are not changed.
