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

Quotes never show inline images: a quoted image is only its body text (caption or file name), which is cut like any text.

## Goals / Non-Goals

**Goals:** one option, one command, one key; no change to the message model or to the cached session.

**Non-Goals:** fixing empty audio quotes (#224); changing quotes in compose buffers, notifications or the room list; fitting the cut to the window width.

## Decisions

### Cut by rows of 80 columns, with one option
The limit N is a number of rows. A buffer line uses `max(1, ceil(visible columns / 80))` rows, and the line that overflows is cut at (rows left × 80) columns. 80 is an internal constant.

This handles the single huge paragraph, which a plain line count would show whole. Alternatives: a second option for the width (more to configure, little gain); real screen lines from the window (the renderer takes no window, and a buffer can be in several windows of different widths). Default 3: enough to recognise the message, and two-line quotes keep today's look.

### Cut the styled text, after styling
A helper, `neoment-room--truncate-quote (LINES)`, takes the already styled lines and returns the shortened list, or nil when they fit. It walks the visible characters of the overflowing line, adding `char-width`, and takes a `substring`, which keeps text properties. Characters whose `invisible` is `neoment-markup` add no width when `neoment-room-hide-markup` is non-nil (`string-width` does not do this: it counts hidden URLs). Zero-width characters following the last one that fits stay with it.

Cutting the markdown before styling would leave unclosed markers and broken links visible. If only hidden markup follows the last visible character that fits, nothing is cut from that line.

`…` is appended to the last line shown, not on a line of its own (which would cost a row). It has `neoment-decoration`, so copies leave it out.

### The limit applies to text lines only
The sender line, the `┃ …` placeholder and the emote prefix are added outside the helper. Issue #224 can therefore add an attachment bubble line to the quote next to the sender line, and pass only the caption through the helper, without touching the limit. Both changes edit the same block, so whichever lands second has a small merge.

### Buffer-local list of expanded ids
`neoment-room--expanded-quotes`, a buffer-local list of effective ids (`neoment-message-effective-id`). Present means expanded. It follows `neoment-room--image-heights`, dies with the buffer, and needs no cleanup hook: an id whose message was removed is only an unused string, and is right again if the message is loaded back. Using the effective id, the same as the text-property key, and not `neoment-message-id`, keeps the state when the reply is edited. Storing it in the message struct was rejected, as it would leak view state into the model and into other buffers.

### `TAB`
`TAB` is already "fold" in the room list and "toggle members" in room info, and is free in the room map, in its parent `special-mode-map`, in the link, reaction and image keymaps, in transient's own maps and in PR #223. Only `"TAB"` is bound, not also `"<tab>"` as in the room list: in GUI frames Emacs turns an unbound `<tab>` into `TAB`, and a second binding would need a duplicate menu entry. Single letters left (such as `x` or `T`) have no such precedent. `z` was rejected since a reply can itself hold an image to zoom.

### Point is corrected by the command
The generic restore is right for ordinary renders but not for a toggle, as the text before point changes length. `neoment-room-toggle-reply-quote` handles it without changing `neoment-room-render-buffer`:

1. Find the message with `neoment-room-message-at-point`, and whether the current line is a quote line. The property is not on the margin anchor that starts a header line, so test the last character of the line, not the first.
2. Off the quote, remember the distance from point to the end of the message. No inline image can be in between: it is always below the header line, which in a reply belongs to the quote.
3. Flip the state and render.
4. Off the quote, go back from the end of the message by that distance: nothing after the quote changed. On the quote, the generic restore is right unless its position is past the quote, in which case go to the last quote line.

On an inline image line the generic restore already returns to the image, so steps 2 and 4 are skipped.

### No expand-all command
Left out. It needs a default flag plus per-message exceptions, or a pass over all messages that misses the ones loaded later, plus another key and menu entry. `neoment-reply-quote-max-lines` is read in the buffer at render time, so `M-x set-variable` then `g` (or a buffer-local value) already shows all quotes. It can be added later without changing this design.

### Toggling when nothing is cut
The command calls the same helper to learn whether the quote is longer than the limit; if not, it shows a message and leaves the state alone. So pressing `TAB` on a short quote has no delayed effect if the original is later edited into a long one.

## Risks / Trade-offs

- [In windows narrower than 80 columns, 3 rows can wrap to more screen lines] → still bounded; the user can lower the option.
- [A hidden closing code fence counts as a line, so expanding may reveal just an empty row] → harmless; a special case is not worth the code.
- [A cut can split a multi-character emoji] → cosmetic, and only at the cut.
- [Another window on the same buffer, or the window start inside the toggled message, keeps the generic offset and may shift by a few lines] → only on a user's own toggle; redisplay keeps point visible.
- [`…` at the end of a quote may also be the author's own] → `TAB` tells: it says the quote is already full.
- [Users lose the full quote they see today] → `nil` restores it; documented in the README.
