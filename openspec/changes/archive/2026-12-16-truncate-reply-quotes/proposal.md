# Proposal

## Why

A reply shows the whole body of the message it replies to, so a long original takes more space than the reply and the timeline is hard to scan (issue #225). The quote should be short by default, with a way to read the rest from the keyboard.

## What Changes

- Reply quotes in room and thread buffers are cut to a few rows of text, ending in `…` when something was hidden. The `┃ <sender>:` line and the bubble of a quoted attachment always show in full. One very long line is cut too, not only quotes with many lines.
- New option `neoment-reply-quote-max-lines` (default `3`); `nil` shows every quote in full, as today.
- New command `neoment-room-toggle-reply-quote`, bound to `TAB` and listed in the `M` room menu. It expands or cuts the quote of the message at point, from any line of that message.
- The choice is remembered per message for as long as the buffer lives, so new events, `g` and edits of the reply don't undo it.

Not included: a command to expand or collapse every quote (optional in the issue; see design.md).

## Capabilities

### New Capabilities
None.

### Modified Capabilities
- `room-timeline`: "Message body rendering" and "Attachment reply quotes" limit the quoted lines; new requirements for the limit, the cut of long lines, and the per-message expanded state.
- `message-actions`: `TAB` joins the room mode message keys; new requirements for toggling the quote of the message at point.

## Impact

- `neoment-config.el`: one new option.
- `neoment-room.el`: quote rendering, buffer-local expanded state, the command, its key and its menu entry.
- `README.md`: key table and options table.
- Tests: `test/neoment-room-test.el`, `test/neoment-actions-test.el`, `test/neoment-media-test.el`.
- Builds on the `neoment-reply-quote` text property added by PR #223, which is merged. No key of that PR is affected.
- Copying a cut quote copies only the text shown.
