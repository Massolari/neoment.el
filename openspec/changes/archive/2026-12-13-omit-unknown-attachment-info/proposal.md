# Proposal

## Why

Issue #132 reports that forwarding an image sent `"info":{"size":null}` even when the original event had a valid `info.size`. Image attachments dropped `info.size` when the event was read. The code already fixes that half: commit ab0f88f made `neoment-events--attachment` keep `:size` for images. But no spec states this, and no event-reading test checks it.

The other half is still broken. When an attachment's size or mimetype is unknown, neoment sends it as JSON `null`, and the current specs require this. The Matrix spec defines `info.size` as an integer and `info.mimetype` as a string, and both are optional. So `null` is an invalid value that strict clients and servers may reject or misread. Leaving the key out is the correct way to say "unknown".

## What Changes

- Image and sticker attachments keep a valid (non-negative integer) `info.size` from the event, as file, audio and video attachments already do. The code already does this. This change puts it in the spec and adds tests.
- When an attachment message is sent (upload, edit or forward), `info.size` is sent only when it is a non-negative integer and `info.mimetype` only when it is a string. An unknown value is left out instead of sent as `null`.
- When no `info` field at all is known (mimetype, size, `w`, `h`, `duration`, thumbnail), the content has no `info` key.
- **BREAKING** (wire format only): events that used to carry `"size":null` or `"mimetype":null` now leave those keys out. No neoment behavior depends on the null.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: "Attachment info validation" says that an image or sticker keeps a valid `info.size`, and that a malformed image size is dropped.
- `message-compose`: "Attachment message" and "Edit with an attachment" send `info.mimetype` and `info.size` only when known. Otherwise those keys are left out, and an `info` with nothing in it is left out too.
- `message-actions`: "Forward" gains a scenario where a forwarded image keeps its size. "Forwarding ignores stale attachment info" and "Attachment info sent again" leave out an unknown mimetype or size instead of sending null.

## Impact

- `neoment-compose.el`: `neoment-compose--attachment-info` and the attachment branch of `neoment-compose-message-content`, where `info` is added, plus their docstrings and the `neoment-compose--attachment` docstring.
- `neoment-events.el`: no code change expected, since images already keep `:size`. Only tests are added.
- Tests: `test/neoment-compose-test.el`, `test/neoment-actions-test.el` and `test/neoment-events-test.el`. Existing assertions that expect `(mimetype . :null) (size . :null)` are updated.
- No new dependencies. No storage migration is needed, because saved messages are validated again when they are sent.
