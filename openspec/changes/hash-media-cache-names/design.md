# Design

## Context

See proposal.md for why. Current state in `neoment-media.el`:

- `neoment-media-download (mxc name callback)` stores to `(expand-file-name (neoment-media-sanitize name) media-dir)`, reuses that path when it exists, merges concurrent requests by path in `neoment-media--downloads`, and downloads to `<path>.part` before renaming.
- Its callers:
  - `neoment-media-image-file` passes `image-<first 32 hex of sha256(mxc)>`. Inline images, avatars, emoticons, reactions, hover popups and `neoment-media-open-image` all go through it.
  - `neoment-room-open-attachment`, `neoment-room-image-open` and `neoment-room-save-attachment` pass `neoment-media--attachment-file-name`, which is `<effective event id><attachment file name>`. For an edited message the effective id is the original event id, while the attachment comes from the newest edit.
- `neoment-media--open-image-file` copies the cached image to `<sanitised name or "image"><ext>` and hands that copy to the handler with `:filename` set to the same name.
- `neoment-media-sanitize` keeps `[:alnum:]`, so names can hold multibyte letters. `neoment-media--max-body-file-name-length` (100 characters) only limits message bodies used as names. Nothing limits the length of room names, emoticon titles or `content.filename`.

The tests stub `neoment-media-image-file` (helper `neoment-media-test-images`), so changing its internals does not break them. They do check exact names such as `Dev_Room.jpg`, `$vclip.mp4` and `$fdoc.pdf`.

## Goals / Non-Goals

**Goals:**
- One function decides how a media file is named. `neoment-media-download` and the avatar/emoticon copy both use it, so no caller can produce a file that one `mxc://` URL shares with another.
- File names stay readable and keep their extension, so system openers still work.
- File names always fit the 255-byte limit, including the `.part` suffix.

**Non-Goals:**
- Deleting old files in the media directory, or adding a size limit or eviction.
- Changing the user-facing names: the `s` default name, `:filename` and the image-mode buffer name.
- Changing type detection or how inline images are shown.

## Decisions

1. **One helper, `neoment-media--file-name (mxc name)`, used inside `neoment-media-download`.** It returns `<stem>-<hash><ext>`. The fix lives in `neoment-media-download` rather than in each caller, so every present and future caller is safe. The two in-place callers that already add a hash (`neoment-media-image-file`) or an event id (`neoment-media--attachment-file-name`) are simplified instead of combined with it.
   *Alternative:* add the hash at each call site. Rejected, because the bug exists exactly because one caller can forget it.

2. **Hash: the first 32 hex characters of `sha256(mxc)`, the same as `neoment-media-image-file` uses today.** `neoment-media-image-file` passes the name `image`, and the helper produces `image-<32 hex>`, the exact name used today. Every inline image already cached is still found. 32 hex characters cost 33 bytes, well within the budget (decision 4). The readable part does not depend on the hash length, since `:filename` stays readable (decision 6).
   *Alternative:* 12 hex characters, as the issue suggests. Shorter paths, but every inline image cache file would get a new name and be downloaded again after upgrading, and the old files would be left behind. One shared constant can be changed later if shorter paths are wanted.

3. **The extension stays at the end.** After sanitising, `<ext>` is `(file-name-extension name t)` when it matches `\.[A-Za-z0-9]\{1,15\}` exactly. Otherwise the whole name is the stem and there is no extension. This keeps `.pdf`, `.mov`, `.tar.gz` (as `.gz`) and the detected image extension. A junk or very long `content.filename` "extension" cannot break the length budget or end up looking like a type. An empty stem becomes `media`. `neoment-media--open-image-file` keeps its own `image` default for empty names.

4. **Length budget in bytes.** The stem is cut, character by character from the end, until its UTF-8 encoding is at most 150 bytes. With `-` plus 32 hex (33 bytes), an extension of at most 16 bytes and `.part` (5 bytes), the name stays at most 204 bytes, below the 255-byte limit of common filesystems (ext4, APFS, NTFS counts UTF-16 units, which is no larger). Cutting whole characters keeps the name valid UTF-8. This replaces the separate fix for #164. `neoment-media--max-body-file-name-length` keeps its role in choosing the attachment file name and is not reused here.
   *Alternative:* count characters. Rejected, because 100 three-byte characters are already 300 bytes.

5. **Message attachments are cached as `<attachment file name>` plus the hash.** `neoment-media--attachment-file-name` drops the event-id prefix: the hash already makes the file unique per media, and the event id did not change when an edit replaced the file, which caused the stale cases. The same media forwarded in two messages with the same name now shares one file, so it is downloaded once.

6. **The avatar/emoticon copy uses the helper too; `:filename` stays readable.** `neoment-media--open-image-file` copies the cache to `(neoment-media--file-name mxc (concat base ext))` and passes `:filename` as `<base><ext>`, where `base` goes through the same byte cap (a small `neoment-media--file-stem`-style helper shared with decision 4). It still runs `copy-file … t` each time, which also repairs a copy that was changed by hand. Same-named rooms no longer overwrite each other's copy. Handlers that show `:filename` keep showing `Dev_Room.jpg`.

7. **In-flight merging and `.part` handling do not change.** They key on the full path, which now includes the hash, so two different media under one name download in parallel instead of one waiting on the other's result.

## Risks / Trade-offs

- [Old `<event_id><name>` and `<name><ext>` files remain in the media directory] → They are never read again and are harmless. Cleanup stays out of scope, as in `detect-avatar-image-type`.
- [Paths passed to the handler now contain 33 extra characters] → `:filename` stays readable for display; only the path changes.
- [Specs depend on unarchived changes: `Open mxc image` comes from `detect-avatar-image-type`, and `Space avatar actions` from `space-avatar`] → Archive both before this change. The deltas here are written against their text.
- [Very short media directory budget on unusual filesystems (for example, eCryptfs with a 143-byte limit)] → Not covered. The 150-byte stem cap is a single constant that can be lowered.

## Migration Plan

No data migration. After upgrading, message attachments and opened avatars are downloaded or copied once more under their new names. Inline image cache names do not change. Rollback means reverting the commit; the old code would ignore the hashed files.
