# Design

## Context

`neoment-room-render` builds the whole timeline as one propertized string and inserts it. Each line is a `(TEXT . PROPERTIES)` pair. A header line starts with `neoment-room--header` (time + padded name + ` │ `). Every other line starts with `neoment-room--gutter` (28 spaces + ` │ `). `neoment-room--join-lines` adds a `wrap-prefix` of 29 spaces + `│ ` to every line. Rendering only sees buffer text and text properties; no overlays are used. Navigation (`n`/`p`), image placement and image zoom find header lines through the `neoment-header` text property at the line start. Re-render keeps point by `(message key, character offset)`.

See proposal.md for the motivation and specs/ for the required layout.

## Goals / Non-Goals

**Goals:**
- No line carries a spacing prefix. Every "28" / "31" layout constant goes, except the margin width itself.
- Rendering stays a pure string build: no overlays, no per-window work during render.
- Navigation, the stable re-render and copy filtering keep working without changes to their logic.

**Non-Goals:**
- Changing sender-name truncation (`neoment-room--pad-name`) or the time format.
- Grouping consecutive messages from the same sender.
- Making the margin width configurable, or resizing it to the longest name.
- Making the time and sender searchable with `isearch`.

## Decisions

### Margin text through a `display` text property on a one-character anchor

Each non-state header line starts with one decoration character:

```
(propertize " " 'display `((margin left-margin) ,margin-string)
            'neoment-decoration t)
```

`margin-string` is `HH:MM:SS` + space + padded name + space, with its own faces. The anchor is part of the line text, so it carries the line's `neoment-message` / `neoment-header` properties like everything else.

- *Alternative: overlays with a `before-string`.* These are the usual way to fill margins (linum style). But overlays are not part of the string `neoment-room-render` returns, so they would have to be created after insert, deleted on every re-render, and tests that call `neoment-room-render` would not see them. Rejected.
- *Alternative: a `display` property on the first content character.* A margin display spec replaces the text it sits on, so that character would vanish. Rejected.

The anchor is still real text, so `neoment-room--filter-substring` drops it from copies through `neoment-decoration`. Character offsets inside a message shrink by the removed gutter, but they are computed and resolved by the same code, so the stable re-render is unaffected.

### Margin width from a buffer-local `left-margin-width`

`neoment-room-mode` sets `left-margin-width` buffer-locally to `neoment-room-margin-width` (29), a new constant that replaces `neoment-room-header-width`. Emacs applies it whenever the buffer is shown in a window (`set-window-buffer`), in GUI and terminal frames.

Margin widths count the frame's canonical columns, but the margin string is drawn with the buffer's (possibly text-scaled) `default` face. So a buffer-local `text-scale-mode-hook` sets each window's margin with `set-window-margins` to `ceiling(29 × window-font-width / frame-char-width)`. `window-font-width` honours the buffer's face remapping and reports the real (rounded) scaled font, so the margin is never too narrow, and the ratio stays 1 in terminal frames where scaling changes nothing. The buffer-local `left-margin-width` is set the same way, from the selected window. A buffer-local `window-buffer-change-functions` entry refits any window that later shows a scaled buffer, which covers a buffer scaled while not shown (e.g. from `neoment-room-mode-hook`) and a frame with another font.

- *Alternative: `set-window-margins` from `window-configuration-change-hook` on every change.* Only a scaled buffer needs a width other than the buffer-local one, so the buffer-change hook does nothing unless `text-scale-mode` is on. Rejected as extra work.
- *Alternative: `ceiling(29 × text-scale-mode-step ^ amount)`.* Scaled fonts are rounded to whole sizes, so the real ratio can exceed the factor and clip the name; and in terminals it widens the margin for nothing. Rejected.
- *Alternative: a fixed `:height` on the margin string.* It would not follow the user's zoom, unlike the old in-buffer gutter. Rejected.

29 = 8 (time) + 1 + 19 (name) + 1. The left fringe sits between the margin and the text area by default (`fringes-outside-margins` nil) and carries the bar (next decision). The margin string's trailing space is the gap on the bar's left.

### Bar in the left fringe

The `│` between sender and content becomes a bar drawn by the left fringe. `neoment-room-mode` sets `left-fringe-width` buffer-locally to 1 (pixel) and remaps the `fringe` face buffer-locally to a new face `neoment-room-bar` with `face-remap-add-relative`. Like the margin width, Emacs applies the fringe width when the buffer is shown in a window. Emacs draws both fringes with the `fringe` face, so the remap would also paint an 8-pixel bar along the right edge; `neoment-room-mode` therefore also sets `right-fringe-width` to 0. Room buffers use `visual-line-mode` and no fringe indicators. Without a right fringe, Emacs reserves the last text column for the continuation glyph and draws `\` there on wrapped rows (as terminals always do), so the mode sets a buffer-local display table whose `wrap` slot is a space. The table is a copy of `standard-display-table` when there is one, so the user's slots and mappings (e.g. `vertical-border`) are kept; later changes to the standard table do not reach existing room buffers. The last column stays reserved; that is accepted. This also removes the `\` in terminal frames.

The fringe background fills every screen row whatever its height, so the bar is continuous beside soft-wrapped rows and tall inline-image rows. It is not text: copying, character offsets, image column and image width are unaffected, and the renderer needs no per-line code. Terminal frames have no fringe, so they show no bar; that is accepted.

`neoment-room-bar` defaults to `:inherit neoment-comment :inverse-video t`. `neoment-comment` is the face of the date separator line, so the fringe background takes the same colour as that line, and themes can restyle it. Whether the fringe honours `:inverse-video` is unverified; if it does not, the mode instead remaps `fringe` to `:background` set from `neoment-comment`'s foreground when the mode starts (a task checks this).

- *Alternative: draw the bar as a buffer-local `line-prefix`/`wrap-prefix` of `│ `.* Works in terminals too, but on an image row the one-character `│` sits at the text baseline, so the bar shows only a short segment beside each image. It also takes 2 columns from the text area. Rejected.
- *Alternative: the `│` inside the margin string.* Only header lines would have it; continuation and wrapped rows would leave gaps. Rejected.

### Gap between bar and text

Text drawn right against a 1-pixel bar looks cramped, so each screen row of the text area starts with a gap one literal space wide. `neoment-room-mode` sets the buffer-local variables `line-prefix` and `wrap-prefix` to `" "`. Emacs draws the prefix at the start of every screen row: first rows, soft-wrapped rows and image rows alike. The prefix is not buffer text, so copying, character offsets, `current-column`, `n`/`p` and the stable re-render are unaffected. It also shows in terminal frames, where it separates the margin from the text.

A `line-prefix` or `wrap-prefix` text property would override the buffer-local value, so the renderer sets neither on any line.

- *Alternative: a wider fringe with a custom 1-pixel bitmap on its left edge.* The fringe fills its whole width with the face background, so the gap would need a bitmap on every row, and bitmaps do not stretch over tall image rows. Rejected.
- *Alternative: a space at the start of each rendered line.* Wrapped rows would not get it, and it would be copied and counted in offsets. Rejected.

### Faces of the margin string

The margin string is a separate display string, so the `add-face-text-property` that dims a state or redacted header line does not reach it. `neoment-room--header` builds the margin string and applies `neoment-comment` to it itself when the message is redacted, in front of the sender face so the name is dimmed too. State messages get no anchor at all, so their margin stays empty.

### Lines without margin text

Continuation lines, reactions, thread bubbles, date separators, the unread marker, tombstone, typing and loading lines all lose their prefix and start at column 0, right after the gap. `neoment-room--gutter` and `neoment-room--wrap-prefix` are deleted, and `neoment-room--join-lines` no longer sets `wrap-prefix`, and no line carries a `line-prefix` property, so the buffer-local gap applies. `neoment-room--separator` stays, because attachment bubbles use it inside their text.

### Images

`neoment-media--image-text` drops its leading spaces. `neoment-media-image-size` uses `(window-width window)`, which already counts only text-area columns (margins excluded), minus 4.

### Test helper for displayed lines

Rendered strings no longer contain the time and name, so tests get a helper that turns a rendered line into what the window shows: the margin string (when the line has an anchor) followed by the text, without the anchor character. The expected-lines fixture then reads `"09:12:44               Alice hi"` for header lines and `"segunda linha ..."` for continuation lines. Tests that only care about the text area compare the buffer text directly.

## Risks / Trade-offs

- [Where the cursor goes on the anchor character is unverified. Point at a header line's start sits on a character that displays in the margin, and Emacs may draw the cursor oddly or let `C-f` look like it does nothing] → The first task is a spike: render one header line, then check cursor display at `bol`, `hl-line`, `C-a`/`C-e`, `n`/`p`, and `current-column` in GUI and `-nw`. If it misbehaves, fall back to overlays with a `before-string` created in `neoment-room-render-buffer` after insert. Spec behavior is the same either way.
- [Point on the anchor: the spike showed that `C-f` from the anchor moves point without moving the cursor] → `n`, `p` and go-to-replied land one character past the anchor (`neoment-room--skip-anchor`), so the first keystroke after a jump is never lost. `C-a` still lands on the anchor; accepted.
- [A window-specific display table (`window-display-table`) takes precedence over the buffer's, so the `\` comes back on wrapped rows] → Accepted; rare.
- [Only `text-scale-mode` refits the margin; other buffer-local `default` remaps (`buffer-face-mode`, a custom `:height` in the mode hook) can clip the name] → Accepted; the spec names text scaling only.
- [`fringes-outside-margins` set to t draws the bar left of the margin] → Accepted; niche setting.
- [Another mode that sets the left margin (`olivetti`, `visual-fill-column`, `display-line-numbers` in margin mode) fights over `left-margin-width`] → Accepted. Room buffers already turn off line numbers. Mention it in the proposal impact; no code is needed.
- [`isearch` for a sender name or a time no longer matches] → Accepted in the proposal. Message actions find messages through text properties, not through visible text.
- [`hl-line` highlights the text area only, so the margin of the current line is not highlighted] → Accepted as a small visual change.
- [Thread windows are opened 50 columns wide; with a 29-column margin, the 1-pixel fringe and the one-space gap, about 19 text columns remain] → Same usable width as today (50 - 31 = 19), so no change. The 60-column rules wrap there, as before.
- [Terminal frames have no fringe, so they show no bar] → Accepted.
- [The fringe bar runs the full window height, below the last message too] → Accepted.
- [A 1-pixel fringe cannot show fringe indicators] → `visual-line-mode` already turns off continuation arrows, and room buffers use no other indicators. Accepted.
- [Another mode that sets `left-fringe-width`, `line-prefix` or `wrap-prefix`, or remaps `fringe`, conflicts with the bar or the gap] → Accepted, as for the margin.
- [`hl-line` does not highlight the gap column] → Accepted as a small visual change.
- [Tests that match `.*Bob │` against buffer text break] → Rewritten in the test tasks to use the displayed-line helper.

## Migration Plan

Display-only change with no stored state. Rolling back means reverting the commit; open room buffers pick up the old layout on their next render, or after reopening for the margin width.
