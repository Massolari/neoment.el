# Proposal

## Why

`neoment-media-download` names each file in the media directory only after the name its caller gives it, and reuses any file already there without checking the `mxc://` URL (issue #150). When the name does not identify the media, a different image or file can be opened than the one asked for:

- A message edit that replaces the attachment keeps the original event id and often the same file name, so `o`, `s` and the image-mode view keep showing the old file (`<event_id><attachment file name>` already exists).
- Avatars, emoticons and reactions are now downloaded through the mxc-keyed image cache (change `detect-avatar-image-type`), but they are still handed to the handler as a copy named `<sanitised name><ext>`. Rooms, spaces or emoticons with the same name share that copy and overwrite each other's file.
- The readable part of the name has no length limit, so a very long room or space name, emoticon title or `content.filename` gives a file name over the 255-byte filesystem limit and the open fails with `File name too long` (issue #164, folded into #150).

## What Changes

- Every file that `neoment-media-download` stores is named `<readable stem>-<hash><ext>`, where `<hash>` comes from the `mxc://` URL. Different `mxc://` URLs never share a file, and the same URL under the same name is still downloaded once and reused. The extension of the name is kept at the end, after the hash.
- The readable stem is sanitised as today and cut so the whole name, including the `.part` suffix used while downloading, stays under 255 bytes, also for multibyte names. Odd or very long "extensions" are treated as part of the stem.
- The image cache (`neoment-media-image-file`) goes through the same naming. Its names (`image-<hash>`) stay as they are today, so already cached inline images are not downloaded again.
- Message attachments are cached under the attachment file name plus the hash, instead of `<event_id><attachment file name>`. A replaced attachment is fetched again.
- The copy handed to the attachment handler for avatars, emoticons and reactions uses the same naming, so same-named rooms no longer share a file. The `:filename` passed to the handler stays readable (`<sanitised name><ext>`, also length-capped).
- The default name offered by `s` (Save attachment) and the image-mode buffer name do not change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `media-attachments`: Authenticated media download says each stored file belongs to one `mxc://` URL; a new requirement describes media file names (readable stem, hash, kept extension, length cap); Open attachment and Open mxc image (added by `detect-avatar-image-type`) point to it, and `:filename` stays readable.
- `room-info`: the Avatar actions scenario for a JPEG avatar checks `:filename` and the extension instead of an exact file name.
- `spaces`: the Space avatar actions scenario for a WebP avatar does the same.

## Impact

- Code: `neoment-media.el` (`neoment-media-download`, `neoment-media-image-file`, `neoment-media--attachment-file-name`, `neoment-media--open-image-file`, plus one new file-name helper).
- Tests: `test/neoment-media-test.el` (open-image file names, attachment paths such as `$vclip.mp4` and `$fdoc.pdf`, new helper tests), `test/neoment-space-info-test.el` (`Dev_Room.jpg`, `Neovim_Brasil.webp` path checks), `test/neoment-quit-test.el` (only if it checks the path).
- User-visible: paths passed to `neoment-on-open-attachment-function` now contain a hash before the extension. Files already in the media directory under the old message-attachment and avatar-copy names are no longer read and are not deleted. Inline image cache files keep their names.
- Ordering: this change modifies requirements added by `detect-avatar-image-type` and `space-avatar`, which are not archived yet. Archive those two first.
- No HTTP, API or dependency changes.
