# Proposal

## Why

Forwarding (`w`) always sends the source message's markdown body as the caption. For a media event whose `body` is just its filename (the usual captionless form), that filename is treated as a caption and rendered as markdown, so the forwarded event gets a `format`/`formatted_body` and e.g. `my_file_name.png` comes out italicized (issue #129). Editing such a message already treats the filename body as "no caption"; forwarding does not.

## What Changes

- When the forwarded message has an attachment and its plain `body` equals the attachment's filename, forward it captionless: `body` is the filename and there is no `format` or `formatted_body` (the existing blank-caption rule of compose, from #112).
- The attachment's filename for forwarding is resolved the same way as for editing: the event's `filename` when it is a non-empty string, else the `body` when it looks like a file name for the mimetype (events from clients that omit `filename`). Such a forward now also sends that `filename`.
- A real caption (body differs from the filename) is forwarded as today: its markdown, from HTML when present.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `message-actions`: the "Forward" requirement now points to two new requirements: "Forwarded attachment filename" (the edit's resolution: body used as filename when it looks like one) and "Forward without a caption" (a body equal to the filename forwards captionless).

## Impact

- `neoment-room.el`: `neoment-room-forward` only (reuses `neoment-room--compose-attachment` and the blank-caption handling of `neoment-compose-message-content`).
- `test/neoment-actions-test.el`: new forward tests; the existing `neoment-actions-forward` fixture (body `pic.png` equal to its filename, with a `formatted_body`) is adjusted, since that case now forwards captionless.
- No API, storage or dependency changes.
