# Proposal

## Why

Attachment `info` fields are read with no type checks (issue #67). When an `m.image`, `m.file`, `m.audio`, `m.video` or `m.sticker` event has an `info` that is not an object (a string, say), reading it signals `wrong-type-argument`. That error fails the whole sync batch, so one malformed event from any sender can stop a room, or the whole client, from updating. Non-number `info.w`/`info.h` values get through parsing and then signal in the inline image sizing code, outside the `ignore-errors` that protects image creation. Thumbnails already follow a "use it only when it has the right type" rule (`thumbnail_info`); the main `info` fields should follow the same rule.

## What Changes

- Attachment parsing reads `info` only when it is an object. Any other `info` (a string, number, boolean or list) is treated as absent: the attachment is still created from the mxc `url`, with no mimetype, size, dimensions or duration.
- Each `info` field is kept only when its type is right, and is otherwise unknown (nil):
  - `w`, `h`: positive integers (the rule `thumbnail_info` already uses)
  - `size`, `duration`: non-negative integers
  - `mimetype`: strings
- This covers every attachment type that reads `info`: image (including stickers), file, audio and video. The location and thumbnail paths already work this way and stay as they are.
- Inline image sizing ignores a width or height that is not a number of at least 1 and falls back to the window limits. This is a second safeguard, so an unusable size from any source (a cached message, say) cannot signal.
- No **BREAKING** changes. Well-formed events give the same attachments as today.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `matrix-events`: a new requirement for validating attachment `info`. A malformed `info` or field gives an attachment with those details unknown and never signals.
- `media-attachments`: a new requirement that inline image sizing ignores dimensions that are not numbers of at least 1.
- `message-actions`: a new requirement that forwarding ignores a saved attachment mimetype that is not a string and a saved size that is not a non-negative integer, so messages saved before this fix forward without error.

## Impact

- `neoment-events.el`: `neoment-events--attachment` reads `info` fields through the existing path-following helper `neoment-events--get` (which stops at anything that is not a list), with a type check on each field.
- `neoment-media.el`: `neoment-media-image-size` checks that its width and height are numbers.
- Downstream code that reads `:size`, `:duration` and `:mimetype` (bubble text in `neoment-room.el`, forwarding through `neoment-compose-send`) gets either valid values or nil. Forwarding therefore stops passing malformed `info` values on to new events. `neoment-room-forward` and `neoment-compose-msgtype` also guard against malformed values in messages saved before this fix.
- `neoment-compose.el`, `neoment-room.el`: forwarding type-checks the saved mimetype and size.
- Tests: `test/neoment-events-test.el`, `test/neoment-media-test.el`, `test/neoment-compose-test.el`, `test/neoment-actions-test.el` and `test/neoment-sync-test.el`.
