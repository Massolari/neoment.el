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

Add `neoment-room--bubble (content &optional active extra)` to `neoment-room.el`. It does the following:

1. finds the window as `neoment-room--reaction-line` does, `(car (get-buffer-window-list (current-buffer) nil t))`, and moves that lookup into a small helper, `neoment-room--measure-window`. The reaction line, `neoment-room--text-scaled` and `neoment-room--bubble-edges` use it too;
2. calls `(neoment-faces-row-metrics (concat content extra) window face)`, where FACE is `neoment-bubble-active-content` with ACTIVE and `neoment-bubble-content` otherwise, so the content is measured in the face it is drawn in;
3. returns `(neoment-faces-bubble content active metrics window)`. EXTRA is measured only; it is not part of the result.

`neoment-room--attachment-bubble (attachment body &optional extra)` passes EXTRA through. It and `neoment-room--thread-bubble` call it instead of `neoment-faces-bubble`. The properties they add (`neoment-decoration`, `neoment-attachment`, `neoment-thread-indicator`) stay as they are. `neoment-room--reaction-line` still measures the whole reaction line once, because several bubbles share that line. It uses the shared window helper.

*Alternative rejected:* calling `neoment-faces-row-metrics` inside `neoment-faces-bubble` whenever METRICS is nil. That would change every caller, including the rooms list, spaces and room info, and their render cost. It also loses the per-line measurement that reaction lines need.

### D2. Measure the bubble content and the margin text on its row

The `┃ ` prefix of a quoted bubble and the ` (edited)` suffix are drawn in the default font, which `neoment-faces-row-metrics` always includes, so they need not be measured. The margin anchor is different: it holds the sender's display name, and a name with an emoji (for example `Alice 🌸`) is drawn in the emoji font, which can make the glyph row taller than the bubble content alone. The margin is part of the same glyph row, so the caps would be short again.

So `neoment-room--message-lines` passes the margin text, `neoment-room--margin-string`, as EXTRA to `neoment-room--attachment-bubble` when the bubble is the first line of the message, that is when there are no reply-quote lines above it and the message is not a state event (state events have no margin anchor). Under a reply quote the margin is on the first quote line, so EXTRA is nil. The thread indicator always comes after at least one body line, so it never shares a row with the margin anchor and is measured on its own.

A theme that gives `neoment-comment` a larger `:height` or another family could still make the line taller than measured. That case is listed under Risks.

### D3. Re-render on a text-scale change for every capped bubble

`neoment-room--text-scaled` schedules a re-render only when the buffer has a `neoment-reaction` property. The condition is widened to any of `neoment-reaction`, `neoment-attachment` or `neoment-thread-indicator`. These are the room-buffer bubbles that now carry cap images. The scheduling, `neoment-ui-schedule` on idle, and the anchoring of point stay the same.

*Alternative rejected:* marking capped edges with a new text property and testing for it. That adds a property to the buffer and touches `neoment-faces.el` for a condition the existing properties already express.

### D4. Performance

A GUI render now makes one `font-at` call per distinct character of each attachment and thread bubble, about 15–25 calls per bubble. `font-at` was measured in this Emacs at about 0.5 µs per call (2000 calls in 1.1 ms). Font extents are cached by `neoment-faces--font-extents`. Cap image specs are memoised. In terminal frames `neoment-faces-row-metrics` returns nil before probing any font. No extra cache is needed. `neoment-room--quote-text-lines` needs only the caption of a quoted attachment, so the name and caption logic moves to `neoment-room--attachment-parts`, and the caption is read with `neoment-room--attachment-caption`, which builds and measures no bubble. A quoted attachment is therefore measured once, for its bubble line.

## Risks / Trade-offs

- [Theme faces with a larger height on the bubble line, such as ` (edited)`] → the caps can be shorter than the line, as they are today. Accepted: these faces normally keep the default family and height. The margin text, sender face included, is measured (D2).
- [The quoted bubble line gets `neoment-comment` added by `neoment-room--style-line`, but its content is measured in the plain bubble face] → a theme that gives `neoment-comment` another family or a larger height could make the quoted line taller than its caps. Accepted for the same reason.
- [A text-scale change now also re-renders buffers that show attachments or threads but no reactions] → it is scheduled on idle, so a run of scale steps costs one render.
- [No pixel verification in batch] → ERT tests stub `neoment-faces-row-metrics`, `display-graphic-p` and `image-type-available-p` and check the `display` properties. A manual GUI check is a task.

## Migration Plan

No data or configuration changes. To roll back, revert the commit.
