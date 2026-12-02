# Proposal

## Why

Opening some attachments launches the wrong program. One example is a Telegram-bridged `m.video` whose content has `body: "video-output-….mov"` and `mimetype: "video/quicktime"` but no `filename`. The open command saves the download to the media directory as `<event_id>` + `:filename`, and `:filename` is read only from `content.filename`. With no `filename` the cached file has no extension, so the system opener (`open` on macOS, `xdg-open`, `ShellExecute`) treats it as plain text and opens it in a text editor. The Matrix spec says that when `filename` is absent, `body` is the file name. Many bridges and clients send only `body`, so this happens often.

## What Changes

- The file an attachment is downloaded to for opening (and the default name offered when saving) SHALL always end in a usable extension when one can be determined:
  1. `content.filename`, when present (current behaviour);
  2. otherwise `body`, when it looks like a file name (a single line, no path separators, with an extension);
  3. otherwise a name with an extension derived from the attachment's `mimetype` (for example `video/quicktime` → `.mov`, `video/mp4` → `.mp4`).
- If none of these gives an extension, the name is plain `attachment` with no extension, which is no worse than today.
- The `s` (save) prompt default uses the same derived name instead of the literal `attachment` when `filename` is missing.
- Bubble, caption and image-buffer naming do not change. They still use `:filename` exactly as today.

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `media-attachments`: The "Open attachment" requirement changes the on-disk name from `<event_id><filename>` to `<event_id><derived file name>`, adding the fallback order above. The "Save attachment" requirement changes the default name offered in the prompt.

## Impact

- `neoment-media.el`: `neoment-media--attachment-file-name` and `neoment-room-save-attachment` (default name). Adds a small helper that derives a file name from `filename`/`body`/`mimetype`.
- `test/neoment-media-test.el`: new unit tests for the name derivation.
- Files already cached under the old extensionless name are not reused, so the next open downloads the file again under the new name. No migration is needed.
- No new dependencies (`mailcap` is already required).
