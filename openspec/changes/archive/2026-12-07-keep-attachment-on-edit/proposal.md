# Proposal

## Why

Editing an image, file, video or audio message with `e` (`neoment-room-edit`) opens the compose buffer without the message's attachment, so the edit's `m.new_content` goes out as a plain `m.text` with no `url`, `filename` or `info` (issue #126). Per the Matrix spec, `m.new_content` replaces the whole content, so other clients turn the media into text. Neoment hides the bug: when `m.new_content` has no usable attachment it keeps showing the outer one. Also, when the media message has no caption (its `body` is the filename), the edit buffer shows the filename as caption text you can edit.

## What Changes

- Editing a message that has an mxc attachment (image, file, video or audio) opens the compose buffer with that attachment. The edit's `m.new_content` then keeps the attachment's msgtype, mxc `url`, `filename` and `info`, and only the caption changes. The compose buffer name gets the existing ` with the attachment <filename>` suffix.
- The edit buffer is prefilled with the caption only. A message whose `body` is its filename, or that has no `filename` and whose `body` looks like a file name (the same rule the timeline uses to hide the caption), is prefilled empty.
- Clearing the caption sends `body` = the filename and no `format`/`formatted_body`, which the compose code already does for a blank caption. For a message that had no `filename` field, the old `body` (which was the file name) is used as the attachment's filename, so a cleared caption falls back to it and not to `attachment`.
- An attachment sent again (edit or forward) keeps more of its `info`: besides `mimetype` and `size` (still `null` when unknown), it carries `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` when the saved attachment has valid values for them. Forwarding uses the same attachment conversion as editing.
- Editing a location message is refused with `Location messages cannot be edited`. Compose cannot carry a `geo_uri`, so an edit would have turned the location into text.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `message-actions`: "Edit and reply entry" opens the compose buffer with the edited message's attachment and caption, and refuses location messages. "Forward" keeps the extra attachment info.
- `message-compose`: "Initial content" prefills an edit of an attachment message with its caption, empty when the body is the filename. "Attachment message" sends the optional `info` fields (`w`, `h`, `duration`, `thumbnail_url`, `thumbnail_info`) when the attachment has them.

## Impact

- `neoment-room.el`: `neoment-room-edit` (passes `:attachment`, refuses locations), a new helper that turns a timeline attachment plist into a compose attachment plist, shared with `neoment-room-forward`.
- `neoment-compose.el`: `neoment-compose-open` (caption prefill for an edit with an attachment), `neoment-compose-message-content` (optional `info` fields).
- Tests: `test/neoment-actions-test.el`, `test/neoment-compose-test.el`.
- `neoment-events.el`: `neoment-events--attachment` keeps `info.size` for images too (it was dropped), so an edit or forward of an image resends its size. Display of received edits does not change.
