# Proposal

## Why

In the room list, a room whose last message is an attachment with an empty body and no `filename` has no preview line (issue #274). Bridges send such events, e.g. a WhatsApp sticker (`m.sticker`, `body: ""`, only `info.mimetype`). `neoment-rooms--preview-lines` uses the text, else the attachment's `:filename`; both are empty, so the room looks as if it had no message at all.

## What Changes

- When the last message's text is empty and its attachment has no usable file name, the preview shows `<type icon> <label>`, where the label is `Sticker` for a sticker, else the type label the timeline bubble already uses: `Image`, `File`, `Audio`, `Video` or `Location` (`File` for an unknown type).
- An empty-string `:filename` counts as no file name (as in the timeline bubble), so it falls back to the label instead of showing `<icon> ` with nothing after it.
- Previews with text, or with an attachment that has a file name, are unchanged.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `rooms-list`: adds a requirement for the preview of an attachment with empty text and no file name (complements "Last message preview", which is unchanged).

## Impact

- `neoment-rooms.el`: `neoment-rooms--preview-lines` and a small label helper next to it.
- `test/neoment-rooms-test.el`: new test(s) beside `neoment-rooms-previews`.
- No API, dependency, configuration or storage change.
