# Design

## Context

- `neoment-events--attachment` (`neoment-events.el`) fills `:filename` only from `content.filename`. Rendering (`neoment-room--attachment-bubble`), the image buffer name (`neoment-media--show-image-buffer`) and the "Fetching/Opening attachment" messages all read `:filename`.
- `neoment-media--attachment-file-name` (`neoment-media.el`) builds the cache name as `<effective-id>` + `(or :filename "")`. `neoment-media-download` sanitises it, and the result is reused if it already exists.
- `neoment-room-save-attachment` defaults the prompt to `(or :filename "attachment")`.
- `neoment-room-filename-p` already exists, but it requires the extension to appear in the mimetype subtype, and `mov` is not in `quicktime`. That makes it wrong for this purpose.
- `mailcap` is already required. `mailcap-mime-type-to-extension` just echoes the subtype (`video/quicktime` → `quicktime`), so it's no use here. A reverse lookup in `mailcap-mime-extensions` works for some types (`video/quicktime` → `.mov`, `image/jpeg` → `.jpg`, `application/pdf` → `.pdf`) but returns nil for common ones (`video/mp4`, `audio/mpeg`, `audio/ogg`, `video/webm`).

## Goals / Non-Goals

**Goals:**
- Files saved to disk for opening, and default save names, carry an extension the system opener recognises whenever `body` or `mimetype` allows it.

**Non-Goals:**
- Changing how `:filename` is parsed in events, or what bubbles and captions show. A body-as-filename that `neoment-room-filename-p` rejects keeps rendering as a caption.
- Content sniffing of the downloaded bytes (for example with `file --mime-type`).
- Renaming or cleaning up files already cached under the old names.

## Decisions

1. **Derive the name in the media layer, not in event parsing.** Add `neoment-media-attachment-file-name (attachment body)`, a pure function that returns a bare file name. Use it in `neoment-media--attachment-file-name` (with `neoment-message-content` as the body) and in the save default.
   *Alternative*: set `:filename` from `body` in `neoment-events--attachment`. Rejected because it changes caption/bubble rendering and image buffer names (body text would be treated as the filename and the caption hidden), which is out of scope.

2. **Body-as-filename test**: a string of at most 100 characters with no newline, `/`, `\`, `:` or NUL, matching `\.[[:alnum:]]{1,10}\'` where the extension contains a letter (so `Meet at 3.30` is rejected) and the stem is non-empty and does not end in `.`. The directory part of `content.filename` is also dropped, so neither source can name a path. This is deliberately looser than `neoment-room-filename-p`, because the mimetype subtype often doesn't contain the extension (`quicktime`/`mov`, `mpeg`/`mp3`, `plain`/`txt`). Even if a caption like `Done.ok` slips through, the only effect is an oddly named cache file, which is harmless.

3. **Extension from mimetype**: first a small built-in alist of preferred extensions, then a reverse lookup in `mailcap-mime-extensions` (after `mailcap-parse-mimetypes`, which is cheap after the first call; empty extensions are ignored). The alist comes first because system `mime.types` files can map a type to an unusual extension first (`audio/mpeg` → `.m4a`, `image/jpeg` → `.jpe` on Debian). Alist: `video/mp4 .mp4`, `video/webm .webm`, `video/quicktime .mov`, `audio/mpeg .mp3`, `audio/mp4 .m4a`, `audio/ogg .ogg`, `audio/opus .opus`, `image/jpeg .jpg`, `image/png .png`, `image/gif .gif`, `image/webp .webp`, `text/plain .txt`. Ignore mimetype parameters (`; codecs=…`) and case. If nothing matches, add no extension.
   *Alternative*: use the raw subtype as the extension. Rejected because it gives `.quicktime`, `.x-matroska` and similar names that openers don't recognise.

4. **Fallback stem** is `attachment`, matching the existing save default, so the cache name becomes `<event_id>attachment.mp4`. `neoment-media-sanitize` still runs on the result.

## Risks / Trade-offs

- [Previously cached extensionless files are no longer used, so they are downloaded again once] → Acceptable. The cache is disposable.
- [A caption that looks like a file name becomes the cache file name] → Harmless: the file is only named oddly, and the extension is still plausible.
- [The built-in table drifts out of date] → A missing entry falls back to mailcap, and failing that just reproduces today's behaviour.
