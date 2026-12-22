# Proposal

## Why

Issue #281 reported that the caps of reaction bubbles do not line up with their content. PR #282 fixed that for reaction bubbles only. The user now reports the same misalignment on audio message bubbles. The cause is not specific to audio. In a GUI frame the cap glyphs (U+E0B6/U+E0B4) come from the icon font, whose box is shorter than the line. The content's face background fills the whole line, so the caps look short next to it. This happens on every room-buffer bubble that still draws its caps as glyphs: attachment bubbles of every type (audio, image, file, video, location), the same bubbles inside reply quotes, and the thread indicator.

## What Changes

- Attachment bubbles, both in a message and in a reply quote, and the thread indicator bubble in room, thread and preview buffers measure their line with `neoment-faces-row-metrics`. They pass the result, and the window that was measured, to `neoment-faces-bubble`. This is the mechanism reaction bubbles already use. In GUI frames with SVG support, their caps then become one-column SVG images that span the whole line.
- A small room helper measures a bubble's content and wraps it, so every room-buffer bubble gets its caps the same way. The reaction line keeps measuring the whole line at once.
- A `text-scale-mode` change already schedules a re-render when the buffer shows reaction bubbles. It also does so when the buffer shows attachment or thread bubbles, so their caps follow the new size.
- Terminal frames, frames without SVG, and the buffer text, faces and keymaps are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `room-timeline`: a new requirement says that the caps of attachment bubbles (also in reply quotes) and of the thread indicator span the line in GUI frames with SVG support, as the caps of reaction bubbles already do.

## Impact

- `neoment-room.el`: `neoment-room--attachment-bubble`, `neoment-room--thread-bubble`, a new bubble helper shared with `neoment-room--reaction-line`, and `neoment-room--text-scaled`.
- `neoment-faces.el`: no API change. `neoment-faces-bubble` and `neoment-faces-row-metrics` are reused as they are.
- Tests: `test/neoment-room-test.el`.
- Performance: a GUI render makes one `font-at` call per distinct character of each attachment or thread bubble. That costs about 0.5 µs per call on this machine, and font extents are already cached. In terminal frames the measurement returns nil at once.
- Bubbles outside room buffers (rooms list, spaces, room info) are not changed. They can use the same API later.
