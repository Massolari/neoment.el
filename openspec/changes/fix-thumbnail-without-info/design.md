# Design

## Context

`neoment-events--thumbnail` (`neoment-events.el:264-274`) builds the `:thumbnail` plist for video and location attachments. It returns nil unless both `info.thumbnail_info` is non-nil and `info.thumbnail_url` is an mxc URI, then copies `w`, `h` and `mimetype` from `thumbnail_info` without checking their types. The issue (#34) still applies at `origin/main` (a63189f); the function moved from lines 159-169 to 264-274 but is otherwise unchanged.

Consumers of the thumbnail plist:

- `neoment-media--image-attachment` returns it for `video`/`location` messages.
- `neoment-media-add-images` needs only `:mxc-url` (checked with `neoment-events-mxc-p`).
- `neoment-media--create-image` passes `:width`/`:height` to `neoment-media-image-size`, which treats nil as unknown and uses the window limits. A non-number would make `min` signal an error there; that call is outside the `ignore-errors` around `create-image` and runs from the download callback.
- `neoment-room-image-open` sends thumbnails to `neoment-room-open-attachment`, which uses the parent attachment, not the thumbnail.
- `:mimetype` and `:filename` of the thumbnail have no reader.

So missing fields are already handled downstream; only wrongly typed ones are not. JSON is parsed with `:null-object nil`, so `null` values are already nil.

## Goals / Non-Goals

**Goals:**
- Build the thumbnail from a mxc `thumbnail_url` alone.
- Only pass width/height that are numbers and a mimetype that is a string, so no downstream code sees a bad type.

**Non-Goals:**
- Encrypted thumbnails (`info.thumbnail_file`); the client does not handle encrypted media.
- Validating `info` itself or the main image's `w`/`h` (see Risks).

## Decisions

1. **Gate only on `thumbnail_url` being mxc.** Matches the Matrix spec, where `thumbnail_info` is optional. Alternative rejected: guess the size by downloading the thumbnail first; the sizing code already handles unknown sizes.
2. **Read `thumbnail_info` only when it is a cons (a JSON object).** A JSON string or number there would make `alist-get` signal an error, and an error in event processing fails the whole sync batch (`neoment-sync--handle`). Treat anything else as absent.
3. **Type-check each field:** `w`/`h` kept only when `numberp`, `mimetype` only when `stringp`; otherwise nil. Alternative rejected: keep the raw values and harden `neoment-media-image-size`; validating at the parse boundary keeps the plist well-typed for every consumer, which is how the rest of `neoment-events.el` treats event data (e.g. `neoment-events--geo-url`).
4. **Keep the plist shape** (`:type 'image :filename "thumbnail" :url :mxc-url :height :width :mimetype`), with nil values when unknown, so storage and other readers are unaffected.

## Risks / Trade-offs

- [A thumbnail with no size renders at the window limit (full text width, 20% of the height) until the file is loaded] → `create-image` with `:max-width`/`:max-height` only shrinks, so a small thumbnail still shows at its real size; acceptable.
- [Messages already stored without a thumbnail are not fixed until they are re-fetched] → they get one when their event is processed again; no migration is planned.
- [The main image path (`neoment-events--attachment`, `'image` branch) has the same unchecked `w`/`h`] → out of scope here, reported separately.

## Spec placement

The behavior is added as a new `Attachment thumbnails` requirement in `matrix-events` instead of modifying `Attachments`. That requirement's description is already over 500 characters, so any MODIFIED delta of it fails `openspec validate --strict`, and splitting it is a separate change. Its existing sentence ("Video and location thumbnails come from `info.thumbnail_url`/`thumbnail_info`") remains accurate alongside the new requirement.
