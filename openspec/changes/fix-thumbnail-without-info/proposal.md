# Proposal

## Why

Video and location messages lose their inline thumbnail when the sender sets `info.thumbnail_url` but omits `info.thumbnail_info`, which the Matrix spec makes optional (issue #34). `neoment-events--thumbnail` (`neoment-events.el:264-274`) still requires `thumbnail_info` before it builds the thumbnail, so a valid thumbnail is dropped and only the bubble shows.

## What Changes

- A video or location message gets a thumbnail whenever `info.thumbnail_url` is an mxc URI, with or without `info.thumbnail_info`.
- Width, height and mimetype of the thumbnail are read from `info.thumbnail_info` only when it is a JSON object, and only when they have the expected type (positive integer, positive integer, string). An `info` that is not an object gives no thumbnail; otherwise they are left out (nil). The inline image then falls back to the window-based size limits it already uses for images of unknown size.
- A malformed `thumbnail_info` (not an object, or with `w`/`h` that are not positive integers), or an `info` that is not an object, no longer reaches the image-sizing code, where a non-number would signal an error.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-events`: adds an "Attachment thumbnails" requirement: a thumbnail needs only an mxc `info.thumbnail_url`; `thumbnail_info` is optional and its fields are used only when well-typed. The existing Attachments requirement is left as is (it already exceeds the 500-character limit, so modifying it would fail strict validation; its "thumbnails come from `thumbnail_url`/`thumbnail_info`" sentence stays true).

## Impact

- Code: `neoment-events--thumbnail` in `neoment-events.el`.
- Tests: `test/neoment-events-test.el` (attachment tests).
- Consumers checked: `neoment-media--image-attachment`, `neoment-media-add-images` (needs only `:mxc-url`) and `neoment-media-image-size` (treats nil width/height as unknown) already handle missing fields. The thumbnail `:mimetype` has no reader.
- No storage format change, no new dependency.

Closes #34.
