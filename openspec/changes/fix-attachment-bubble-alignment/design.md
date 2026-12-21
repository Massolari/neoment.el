# Design

## Context

See proposal.md (Why). PR #282 (archived change `2026-12-21-fix-reaction-bubble-alignment`) added two pieces:

- `neoment-faces-row-metrics (string &optional window face)` returns the `(ASCENT . DESCENT)` of a line showing STRING in a GUI frame, or nil;
- `neoment-faces-bubble (content &optional active metrics window)`: with non-nil METRICS, a graphic frame and SVG, it puts a one-column SVG cap image as `display` on each edge character.

Only `neoment-room--reaction-line` passes METRICS. `neoment-room--attachment-bubble` and `neoment-room--thread-bubble` still call `(neoment-faces-bubble text)`, so their caps are glyphs.

### Why the audio bubble row is taller than its caps

These values were measured in this user's GUI Emacs (NS port, Emacs 32) with `font-at` and `query-font`. The default font is Iosevka at 14 px.

| Glyph | Font | Ascent | Descent |
|---|---|---|---|
| default text, `│` (U+2502), `↳` | Iosevka | 14 | 4 |
| caps U+E0B6/U+E0B4 | Symbols Nerd Font Mono | 11 | 3 |
| audio icon U+E638, video U+F03D, image U+F02E9, file U+F0219 | Symbols Nerd Font Mono | 11 | 3 |

The `glyf` bounding box of U+E0B6 in `NFM.ttf` is y −421…1649 of 2048 units, about −2.9…11.3 px. So the cap ink fills the icon font's 14 px box. The audio icon's ink is −184…1413, inside that box. The audio bubble text `  Audio: f │ 00:12 │ 12.00 KB` is mostly drawn in Iosevka, so its row is 18 px. As the archived design explains, the content's face background fills the whole row. The cap ink covers only the middle 14 px, which leaves about 3 px uncovered above and 1 px below.

Nothing in this is specific to audio: no glyph in the audio bubble is taller than the default font. Every glyph-cap bubble whose content uses the default font shows the same step whenever the default font's box is taller than the icon font's. That includes all attachment types, quoted attachment bubbles and the thread indicator. The archived design assumed that text-only bubbles look right. That holds only when the default font is no taller than the icon font. Reaction lines are already fixed, because `neoment-faces-row-metrics` always includes the default font.

The attachment bubble shares its line with other text. On the first line of a message that is the margin anchor, a `display` string in the left margin drawn in the default font and the sender face. In a reply quote it is the `┃ ` prefix (Iosevka). On the last line of a message it can be the ` (edited)` suffix in `neoment-comment`. The caption is on its own line, and an inline image is placed on a line below, not on the bubble line (`neoment-media--place-image`).

## Goals / Non-Goals

**Goals:**
- Attachment bubbles (all types, also quoted) and the thread indicator in room, thread, preview and event buffers get line-spanning caps through the existing mechanism, with no change to `neoment-faces.el`.
- One room-level entry point for "measure and wrap", so a bubble added to the timeline later gets the same caps.

**Non-Goals:**
- Bubbles in the rooms list, spaces and room info buffers. They have the same root cause, but they are in other buffers with their own render paths. They can opt in with the same API later.
- Terminal frames and frames without SVG: behaviour is unchanged.
- Changing `neoment-faces-row-metrics` or the cap image.

## Decisions

### D1. A room helper that measures a bubble and wraps it

Add `neoment-room--bubble (content &optional active)` to `neoment-room.el`. It does the following:

1. finds the window as `neoment-room--reaction-line` does, `(car (get-buffer-window-list (current-buffer) nil t))`, and moves that lookup into a small helper, `neoment-room--measure-window`, which both use;
2. calls `(neoment-faces-row-metrics content window)`;
3. returns `(neoment-faces-bubble content active metrics window)`.

`neoment-room--attachment-bubble` and `neoment-room--thread-bubble` call it instead of `neoment-faces-bubble`. The properties they add (`neoment-decoration`, `neoment-attachment`, `neoment-thread-indicator`) stay as they are. `neoment-room--reaction-line` still measures the whole reaction line once, because several bubbles share that line. It uses the shared window helper.

*Alternative rejected:* calling `neoment-faces-row-metrics` inside `neoment-faces-bubble` whenever METRICS is nil. That would change every caller, including the rooms list, spaces and room info, and their render cost. It also loses the per-line measurement that reaction lines need.

### D2. Measure the bubble content, not the whole line

The other text on an attachment or thread line is drawn in the default font (margin anchor, `┃ `, ` (edited)`), and `neoment-faces-row-metrics` always includes the default font. Measuring CONTENT is therefore enough, and it can be done where the bubble is built, before the line is assembled in `neoment-room--message-lines`. A theme that gives `neoment-comment` or a sender face a larger `:height` or another family could make the line taller than measured. That case is listed under Risks.

### D3. Re-render on a text-scale change for every capped bubble

`neoment-room--text-scaled` schedules a re-render only when the buffer has a `neoment-reaction` property. The condition is widened to any of `neoment-reaction`, `neoment-attachment` or `neoment-thread-indicator`. These are the room-buffer bubbles that now carry cap images. The scheduling, `neoment-ui-schedule` on idle, and the anchoring of point stay the same.

*Alternative rejected:* marking capped edges with a new text property and testing for it. That adds a property to the buffer and touches `neoment-faces.el` for a condition the existing properties already express.

### D4. Performance

A GUI render now makes one `font-at` call per distinct character of each attachment and thread bubble, about 15–25 calls per bubble. `font-at` was measured in this Emacs at about 0.5 µs per call (2000 calls in 1.1 ms). Font extents are cached by `neoment-faces--font-extents`. Cap image specs are memoised. In terminal frames `neoment-faces-row-metrics` returns nil before probing any font. No extra cache is needed. `neoment-room--quote-text-lines` calls `neoment-room--attachment-bubble` only for its caption, so that measurement is wasted. It is cheap and is left as it is.

## Risks / Trade-offs

- [Theme faces with a larger height on the bubble line, such as ` (edited)` or the margin sender face] → the caps can be shorter than the line, as they are today. Accepted: these faces normally keep the default family and height.
- [A text-scale change now also re-renders buffers that show attachments or threads but no reactions] → it is scheduled on idle, so a run of scale steps costs one render.
- [No pixel verification in batch] → ERT tests stub `neoment-faces-row-metrics`, `display-graphic-p` and `image-type-available-p` and check the `display` properties. A manual GUI check is a task.

## Migration Plan

No data or configuration changes. To roll back, revert the commit.
