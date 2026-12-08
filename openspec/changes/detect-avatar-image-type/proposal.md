# Proposal

## Why

Opening a room avatar, a space avatar, or an `mxc://` emoticon/reaction always saves the file as `<name>.png` and tells `neoment-on-open-attachment-function` that it is `image/png` (issue #151). Matrix avatars and emoticons are often JPEG, WebP or GIF, so the file gets the wrong extension and the handler gets the wrong type. System openers and custom handlers that trust either one can then show the image wrongly or refuse to open it. The file is also cached by display name, so two rooms with the same name, or a room whose avatar changed, can open a stale image.

## What Changes

- One shared helper in `neoment-media.el` opens an `mxc://` image (avatar, emoticon or reaction). The three call sites use it instead of each having their own copy of the download-and-open code.
- The helper downloads through the existing mxc-keyed image cache (`neoment-media-image-file`). Inline avatars, emoticons and reactions already use this cache, so opening an image that is already shown needs no new download, and a changed avatar is a different file.
- The real image type is found from the downloaded file's first bytes: PNG, JPEG, GIF and WebP signatures, then the system `file` tool. If the type is still unknown, the helper falls back to `image/png`.
- The cached file is copied to `<sanitised name><ext>` in the media directory, with the extension taken from the detected type through `neoment-media--mimetype-extension`. The handler gets that path, plus `:mimetype` and `:filename` matching the detected type.
- `neoment-room-info-open-avatar`, `neoment-space-open-avatar` and the emoticon/reaction branch of `neoment-room-open-attachment` call the helper. Their messages, key bindings and `:origin` values do not change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `media-attachments`: Open attachment no longer says emoticons/reactions are saved as `<sanitised title>.png`. A new requirement covers how all `mxc://` images opened outside messages are named and typed (avatars, emoticons, reactions).
- `room-info`: Avatar actions points `o` to the shared image-open behaviour, so the file and mimetype follow the real image type.
- `spaces`: Space avatar actions drops the fixed `<space name>.png` and points to the shared image-open behaviour. (This requirement is added by the in-flight `space-avatar` change, so that change must be archived first.)

## Impact

- Code: `neoment-media.el` (new helper and a type sniffer; the emoticon branch of `neoment-room-open-attachment`), `neoment-room-info.el` (`neoment-room-info-open-avatar`), `neoment-space.el` (`neoment-space-open-avatar`).
- Tests: `test/neoment-space-info-test.el` (`neoment-space-open-avatar` currently stubs `neoment-media-download` and expects `Neovim_Brasil.png`), plus new tests in `test/neoment-media-test.el`.
- User-visible: custom `neoment-on-open-attachment-function` handlers get the real `:mimetype` and a matching file extension for `avatar`, `emoticon` and `reaction` origins. Old `<name>.png` files already in the media directory are no longer read. They are not deleted.
- No HTTP layer, API or dependency changes.
