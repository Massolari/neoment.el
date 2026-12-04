# Proposal

## Why

Forwarding an attachment (issue #98) sends malformed or wrong events. An attachment with no `filename` is built as `(filename . nil)`, which `json-serialize` writes as `"filename":{}`, an object where the Matrix spec expects an optional string. And the forwarded `msgtype` is guessed only from the mimetype, so an image or sticker whose event carried no `info.mimetype` is forwarded as `m.file` and shows up as a generic file in the target room.

## What Changes

- The `m.room.message` content built for an attachment leaves the `filename` key out when the attachment has no filename (nil, empty, or not a string), instead of writing `"filename":{}`.
- An attachment plist given to the compose layer may carry `:type` (`image`, `video`, `audio`, `file`). When it is one of these, the `msgtype` comes from it (`m.image`, `m.video`, `m.audio`, `m.file`); otherwise the existing mimetype guess applies.
- Forwarding passes the original attachment's `:type` through (a sticker is already parsed as `image`, so it is forwarded as `m.image`). It forwards the saved filename only when it is a non-empty string.
- The stale-info rule changes: a mimetype that is not a string still gives `m.file`, but only when the attachment has no usable `:type`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-compose`: the "Attachment message" and "Edit with an attachment" requirements change so the `msgtype` prefers the attachment type over the mimetype guess. A new "Attachment filename" requirement leaves `filename` out when the attachment has none.
- `message-actions`: the "Forward" and "Forwarding ignores stale attachment info" requirements. Forwarding keeps the original attachment type and leaves out a missing or malformed filename.

## Impact

- `neoment-compose.el`: `neoment-compose-msgtype` (new optional type argument) and the attachment branch of `neoment-compose-message-content`. The `neoment-compose--attachment` docstring adds `:type`.
- `neoment-room.el`: `neoment-room-forward` (adds `:type`, validates `:filename`).
- Tests: `test/neoment-compose-test.el` and `test/neoment-actions-test.el`.
- No API, dependency or configuration changes. Uploads (`neoment-media.el`) send no `:type` and always have a filename, so they behave as before.
