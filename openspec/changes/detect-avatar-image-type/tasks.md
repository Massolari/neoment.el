# Tasks

## 1. Image type detection

- [x] 1.1 Add `neoment-media--image-mimetype (file)` to `neoment-media.el` (design decision 3). It reads the first 16 bytes with `insert-file-contents-literally` and matches the PNG, JPEG, GIF87a/GIF89a and RIFF…WEBP signatures. When none match, it falls back to `file --mime-type -b` (only when `file` exists, and only for results that start with `image/`). Otherwise it returns nil. Verify with ERT tests in `test/neoment-media-test.el`: write temp files with each signature and check the mimetype; an extensionless file of random bytes returns nil when `executable-find` is stubbed to return nil; a file named `x.png` that holds JPEG bytes returns `image/jpeg`.

## 2. Shared open helper

- [x] 2.1 Add `neoment-media-open-image (mxc name origin)` to `neoment-media.el` (design decisions 1, 2, 4, 5). It calls `neoment-media-image-file`. On error it shows `Error fetching attachment: <msg>` and does not call the handler. On success it detects the type (falling back to `image/png`), takes the extension from `neoment-media--mimetype-extension` (falling back to `.png`), and copies the cache file over `<(neoment-media-sanitize name)><ext>` in `(neoment-storage-media-dir)`. A copy error is reported the same way. It then calls `neoment-media--call-handler` with the copy and `(:type image :mimetype <type> :url <https url> :mxc-url mxc :filename <name+ext> :origin origin)`. Verify with ERT tests that stub `neoment-media-image-file` to write fixture bytes into a temp media dir:
  - JPEG bytes with name `Dev Room` give `Dev_Room.jpg` and `image/jpeg`.
  - WebP and GIF bytes give `.webp`/`.gif`.
  - Unknown bytes give `.png`/`image/png`.
  - Opening a second mxc under the same name overwrites the copy with the new bytes.
  - A download error shows the message and does not call the handler.

## 3. Call sites

- [x] 3.1 Replace the body of the `mxc` branch of `neoment-room-open-attachment` with `(neoment-media-open-image url title origin)`. Verify with an ERT test in `test/neoment-media-test.el`: `o` on a text span with a `neoment-emoticon` property whose mxc serves GIF bytes passes a `.gif` file with `image/gif` and origin `emoticon`; a `neoment-reaction` with shortcode `:blob:` and WebP bytes passes `blob.webp` with origin `reaction`.
- [x] 3.2 Make `neoment-room-info-open-avatar` call `(neoment-media-open-image avatar (neoment-room-display-name neoment--room-id) 'avatar)` and keep the `No avatar image to open` guard. Verify with an ERT test (next to the existing room-info test in `test/neoment-space-info-test.el`): a room `Dev Room` with a JPEG avatar opens `Dev_Room.jpg` with `image/jpeg` and origin `avatar`. The existing `No avatar image to open` assertion must still pass.
- [x] 3.3 Make `neoment-space-open-avatar` call `(neoment-media-open-image avatar (neoment-room-display-name neoment-space--id) 'avatar)`. Update `neoment-space-open-avatar` in `test/neoment-space-info-test.el` to stub `neoment-media-image-file` instead of `neoment-media-download`. With WebP fixture bytes it should check for a file named `Neovim_Brasil.webp`, `:mimetype` `image/webp`, origin `avatar`, `:mxc-url` `mxc://s/av`. The error case should still show `Error fetching attachment: boom`.
- [x] 3.4 Confirm that no `".png"` or `"image/png"` literal remains in `neoment-room-info.el`, `neoment-space.el` or the open-attachment code of `neoment-media.el` (clipboard code excepted): `grep -n 'png' neoment-room-info.el neoment-space.el neoment-media.el`.

## 4. Integration checks

- [x] 4.1 Run `make compile lint test` and verify everything passes with no new byte-compile or package-lint warnings.

## Workflow follow-up

- Archive the in-flight `space-avatar` change before archiving this one, since the `spaces` delta modifies its `Space avatar actions` requirement.
