# Design

## Context

See proposal.md for the motivation. What shapes the approach in `neoment-room.el`:

- `neoment-room--message-lines` builds the quote: a sender line, then one `┃ <line>` per non-empty line of the styled body of `neoment-room-replied-message`. Every render erases the buffer and rebuilds all messages.
- `neoment-room--style-body` gives each character its faces, `neoment-link` and the `invisible` value `neoment-markup`, over the whole body (so code fences and emphasis are already resolved before lines are split).
- `neoment-room-render-buffer` restores point as message key + character offset from the start of the message. The quote is at the start, so changing its length shifts every offset in the body.
- The `neoment-message` key is the *effective* id, which stays the original event id when the message is edited. `neoment-message-id` does not: an edit sets it to the id of the edit event.
- Per-message view state already exists: the buffer-local `neoment-room--image-heights`.
- A test requires every key bound directly in `neoment-room-mode-map` to have an entry in `neoment-room-menu`.
- PR #223 puts `neoment-reply-quote` on quote text, so that `o` skips quoted links. This change needs that property.

Quotes never show inline images: a quoted attachment is its bubble line (#224, merged) followed by its caption, if any.

## Goals / Non-Goals

**Goals:** one option, one command, one key; no change to the message model or to the cached session.

**Non-Goals:** changing the attachment bubble of a quote; changing quotes in compose buffers, notifications or the room list; fitting the cut to the window width.

## Decisions

### Cut by rows of 80 columns, with one option
The limit N is a number of rows. A buffer line uses `ceil(visible columns / 80)` rows, and the line that overflows is cut at (rows left × 80) columns. 80 is an internal constant.

This handles the single huge paragraph, which a plain line count would show whole. Alternatives: a second option for the width (more to configure, little gain); real screen lines from the window (the renderer takes no window, and a buffer can be in several windows of different widths). Default 3: enough to recognise the message, and two-line quotes keep today's look.

### Cut the styled text, after styling
A helper, `neoment-room--truncate-quote (LINES)`, takes the already styled lines and returns the shortened list, or nil when they fit. It walks the visible characters of the overflowing line, adding `char-width`, and takes a `substring`, which keeps text properties. Characters whose `invisible` is `neoment-markup` add no width when `neoment-room-hide-markup` is non-nil (`string-width` does not do this: it counts hidden URLs). Zero-width characters following the last one that fits stay with it.

Cutting the markdown before styling would leave unclosed markers and broken links visible. If only hidden markup or blanks follow the last visible character that fits, nothing is cut from that line.

A line without visible text (only hidden markup, such as a code fence, or only blanks, no-break space included) takes no rows and is dropped from a cut quote. `…` appears only when visible text was left out, so the walk goes on past the limit until it finds some; when there is none the helper returns nil and the full quote is shown, blank rows included. Counting such lines as rows made a short code block look cut, with `TAB` revealing only an empty row. With `neoment-room-hide-markup` nil, fences are visible text and count.

`…` is appended to the last line shown, not on a line of its own (which would cost a row). It has `neoment-decoration`, so copies leave it out.

### The limit applies to text lines only
The sender line, the attachment bubble, the `┃ …` placeholder and the emote prefix are added outside the helper, so they are never counted or cut, however long a file name is. `neoment-room--quote-text-lines` returns the body lines, or only the caption lines of an attachment. The render and the toggle both use it, so they agree on whether a quote is cut.

### Buffer-local list of expanded ids
`neoment-room--expanded-quotes`, a buffer-local list of effective ids (`neoment-message-effective-id`). Present means expanded. It follows `neoment-room--image-heights`, dies with the buffer, and needs no cleanup hook: an id whose message was removed is only an unused string, and is right again if the message is loaded back. Using the effective id, the same as the text-property key, and not `neoment-message-id`, keeps the state when the reply is edited. Storing it in the message struct was rejected, as it would leak view state into the model and into other buffers.

### `TAB`
`TAB` is already "fold" in the room list and "toggle members" in room info, and is free in the room map, in its parent `special-mode-map`, in the link, reaction and image keymaps, in transient's own maps and in PR #223. Only `"TAB"` is bound, not also `"<tab>"` as in the room list: in GUI frames Emacs turns an unbound `<tab>` into `TAB`, and a second binding would need a duplicate menu entry. Single letters left (such as `x` or `T`) have no such precedent. `z` was rejected since a reply can itself hold an image to zoom.

### Point is corrected by the command
The generic restore is right for ordinary renders but not for a toggle, as the text before point changes length. `neoment-room-toggle-reply-quote` handles it without changing `neoment-room-render-buffer`:

1. Find the message with `neoment-room-message-at-point`, and whether the current line is a quote line. The property is not on the margin anchor that starts a header line, so test the last character of the line, not the first.
2. Off the quote, remember the distance from the end of the quote to point. No inline image can be in between: it is always below the header line, which in a reply belongs to the quote.
3. Flip the state and render.
4. Find the message again by its id; if it is no longer shown, keep the generic restore. Off the quote, go forward from the end of the quote by that distance, at most to the end of the message. On the quote, the generic restore is right unless its position is past the quote, in which case go to the end of the quote.

The distance is not measured from the end of the message because the render in step 3 also draws changes still waiting for the idle render (`neoment-room-refresh`): a reaction, thread bubble, receipt or ` (edited)` can appear or go away after the body. Rendering once before measuring was rejected: it renders twice, and point itself can move in that render.

On an inline image line the generic restore already returns to the image, so steps 2 and 4 are skipped.

### No expand-all command
Left out. It needs a default flag plus per-message exceptions, or a pass over all messages that misses the ones loaded later, plus another key and menu entry. `neoment-reply-quote-max-lines` is read in the buffer at render time, so `M-x set-variable` then `g` (or a buffer-local value) already shows all quotes. It can be added later without changing this design.

### Toggling when nothing is cut
The command calls the same helper to learn whether the quote is longer than the limit; if not, it shows a message and leaves the state alone. So pressing `TAB` on a short quote has no delayed effect if the original is later edited into a long one.

## Risks / Trade-offs

- [In windows narrower than 80 columns, 3 rows can wrap to more screen lines] → still bounded; the user can lower the option.
- [Lines without visible text are dropped from a cut quote but shown in a full one, so a short code block keeps the empty rows of its hidden fences] → same look as without a limit.
- [A pending edit that changes the body itself moves the text after the change] → point stays in the message.
- [A cut can split a multi-character emoji] → cosmetic, and only at the cut.
- [Another window on the same buffer, or the window start inside the toggled message, keeps the generic offset and may shift by a few lines] → only on a user's own toggle; redisplay keeps point visible.
- [`…` at the end of a quote may also be the author's own] → `TAB` tells: it says the quote is already full.
- [Users lose the full quote they see today] → `nil` restores it; documented in the README.
