# Proposal

## Why

Issue #288: in a graphical frame, the bubbles in the rooms list user line and the `Joined`, `Suggested` and `Preview` bubbles in the space buffer are misaligned with their caps. The face background sticks out above and below the rounded caps. `neoment-rooms--user-line` and `neoment-space--room-line` call `neoment-faces-bubble` with no row metrics and no window, so the caps stay icon-font glyphs (ascent/descent 11/3) that are shorter than the default font's row (for example 14/4). #282, #283 and #287 fixed the same bug in the room and room info buffers with the shared `neoment-faces-measured-bubble` helper, and this change applies it to the two remaining buffers.

## What Changes

- The rooms list user line builds its bubble with `neoment-faces-measured-bubble`. The bubble content, plus the sync status that follows it on the same row, is measured in the window that shows the rooms list. In graphical frames with SVG support, the caps become one-column SVG images that span the whole row.
- The rooms list render finds its window, and the frame used for the bubble edges, in any frame, as the room and room info buffers do. A rooms list rendered while no window shows it is rendered again once a window shows it. A `text-scale-mode` change in the rooms list schedules one re-render when a graphical window shows it.
- The space buffer's `Joined`, `Suggested` and `Preview` bubbles are built with `neoment-faces-measured-bubble`. Each one is measured with the rest of its tree line (indent, icon, name and topic), in the window that shows the space buffer.
- The space buffer can be rendered again from the hierarchy it already has, with no new request. It uses this when it was rendered while hidden and a window then shows it, and after a `text-scale-mode` change while a graphical window shows it. Point stays on its item, and the avatar is shown again.
- The bubble edges of the space buffer come from the frame that shows it, not the selected frame.
- Terminal frames, frames without SVG, and the buffer text, faces and keys stay as they are.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `rooms-list`: a new requirement says that the caps of the user line bubble span their line in graphical frames with SVG support, also after the list is first shown and after a text-scale change.
- `spaces`: a new requirement says the same for the `Joined`, `Suggested` and `Preview` bubbles of the space tree. The buffer is rendered again from the hierarchy it already has when it is first shown and after a text-scale change.

## Impact

- `neoment-rooms.el`: `neoment-rooms--user-line`, `neoment-rooms-refresh` (window lookup, bubble edges, re-render once shown), `neoment-rooms-mode` (a buffer-local `text-scale-mode-hook`), and a new `neoment-rooms--text-scaled`.
- `neoment-space.el`: `neoment-space--room-line`, `neoment-space--fetch-page`, `neoment-space--insert`, `neoment-space-mode` (a buffer-local `text-scale-mode-hook`), and new functions that render the cached hierarchy, in the buffer's window when there is one.
- `neoment-faces.el` is not changed. It already provides `neoment-faces-measured-bubble`, `neoment-faces-measure-window` and `neoment-faces-buffer-bubble-edges`.
- Tests: `test/neoment-rooms-test.el` and `test/neoment-space-info-test.el`.
