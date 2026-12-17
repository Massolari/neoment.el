# Design

## Context

See proposal.md - Why. Today:

- `neoment-room--message-lines` (`neoment-room.el`) builds a message as quote lines followed by body lines. Only the first line gets the line properties `neoment-header t` and `neoment-state`; every line gets `neoment-message`. For a message with an attachment the first body line is the bubble from `neoment-room--attachment-bubble`, whose text already carries `neoment-attachment t` (also inside a quote, where it is combined with `neoment-reply-quote`).
- `neoment-media-add-images` (`neoment-media.el`) walks the buffer line by line over runs of `neoment-header`, and for each message with an image attachment keeps a marker at that line. `neoment-media--place-image` inserts the image line at the end of the marker's line. So for a reply the image goes after `┃ <sender>:`.
- Other code that relates an image to "its header": `neoment-media--image-key-at-point` (with HEADER, used by `z`) accepts a line whose bol has `neoment-header`; `neoment-media--show-image` and `neoment-media--start-above` treat the line just above the image line as the header (they compute it with `line-beginning-position 0`, never by property); `neoment-media--reserved-lines` reserves room for "the line above" the image. The position-preserving render code (`neoment-room--position-anchor` and friends) only cares about `neoment-image` lines and is unaffected.

## Goals / Non-Goals

**Goals:**
- Anchor the image to the message's own attachment bubble line, so it never lands inside a reply quote.
- Keep the rendering of messages without a reply quote byte-identical (their bubble line is their header line).

**Non-Goals:**
- Showing images inside reply quotes (the spec forbids it).
- Changing the layout of the quote, the bubble or captions.
- Scrolling a reply's quote into view when it does not fit with the image (the image wins).

## Decisions

### Mark the bubble line with a line property `neoment-image-anchor`

In `neoment-room--message-lines`, when the message has an attachment, the bubble line (the first body line) gets the line property `neoment-image-anchor t`, added through the line's PROPERTIES so it covers the whole line, header prefix and newline included, like `neoment-header`. `neoment-media-add-images` then scans for `neoment-image-anchor` instead of `neoment-header`, keeping the same line-by-line loop (adjacent anchor lines of consecutive messages still share a property run). `neoment-media--place-image` is unchanged: it already inserts at the end of the marker's line.

Alternatives considered:
- **Skip quote lines when scanning from the header** (move forward while the line ends in `neoment-reply-quote` text). Keeps `neoment-room.el` untouched, but depends on how quote text is propertized, which `neoment-room.el` owns; a new kind of quote line or decoration would silently break it.
- **Reuse the existing `neoment-attachment` text property** of the bubble (first position in the message with `neoment-attachment` and without `neoment-reply-quote`). It is character-level, not at bol, so the scan and the `z` lookup would need per-message searches instead of a simple bol check; and it couples placement to the bubble's text properties.
- **Put the quote after the body**. Changes the established reply layout; out of scope.

The explicit line property states the intent ("the image goes below this line") where the layout is decided, and costs one property on one line.

### `z` also works on the anchor line

`neoment-media--image-key-at-point` with HEADER accepts a line whose bol has `neoment-header` or `neoment-image-anchor`. For a message without a quote both are the same line. For a reply the user (keyboard-only) naturally lands on the bubble line right above the image, so `z` there should work; the header line keeps working as specified.

### Scroll-into-view prefers the message header line

`neoment-media--show-image` asks `neoment-media--image-start` for the top line, then `neoment-media--start-above` places it below the scroll margin as before. The top line is the message's header line (found by walking back from the bubble line over lines of the same message to the one with `neoment-header`) when the lines from it through the image fit between the top and bottom scroll margins, which is the usable height plus `neoment-media--reserved-lines` lines. Otherwise it is the line above the image (the bubble line), or point's line when point is above the bubble (on a reply's header or quote lines), so redisplay never has to move point. For a message without a quote the header is the bubble line, so the behaviour is unchanged.

Alternative considered: always use the bubble line. Simpler, but `z` on a reply's `┃ Alice:` line then pushed point above the window start and redisplay moved it, breaking "Point SHALL NOT move".

## Risks / Trade-offs

- [A future body layout puts something between the bubble and its caption, or a message has an image attachment without a bubble line] → The anchor is set exactly where the bubble is pushed, and an image attachment always produces a bubble; a test for the caption case guards the order.
- [Tests that locate the header via "line above the image" (`neoment-media-test-header-start`)] → Still correct for the non-reply fixtures they use; new reply tests assert the exact line order instead.
- [Messages whose header line is a state or redacted line] → They have no attachment, so no anchor and no image, as today.
