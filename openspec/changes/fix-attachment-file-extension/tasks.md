# Tasks

## 1. Name derivation

- [x] 1.1 In `neoment-media.el`, add `neoment-media--mimetype-extension (mimetype)`. It strips any `;` parameters and lowercases the input, then returns the extension (with leading dot) from a built-in alist, falling back to a reverse lookup in `mailcap-mime-extensions` (after `mailcap-parse-mimetypes`, ignoring empty extensions). Alist: (`video/mp4`, `video/webm`, `video/quicktime`, `audio/mpeg`, `audio/mp4`, `audio/ogg`, `audio/opus`, `image/jpeg`, `image/png`, `image/gif`, `image/webp`, `text/plain`), or nil. Verify with ERT tests in `test/neoment-media-test.el`: `video/quicktime` → `.mov`, `video/mp4` → `.mp4`, `audio/mpeg` → `.mp3`, `video/mp4; codecs=avc1` → `.mp4`, `application/x-unknown-thing` → nil, nil → nil.
- [x] 1.2 Add `neoment-media-attachment-file-name (attachment body)`. It returns the last path component of `:filename` when that is non-empty and not `.`/`..`; otherwise `body` when it is at most 100 chars, a single line with no `/`, `\`, `:` or NUL, and ends in `.<1–10 alnum, with a letter>` after a non-empty stem not ending in `.`; otherwise `"attachment"` plus `neoment-media--mimetype-extension` of `:mimetype`, or plain `"attachment"`. Verify with ERT tests that cover the four spec scenarios of "Attachment file name" (filename present → `report.pdf`; body `video-output-2.mov` + `video/quicktime` → `video-output-2.mov`; caption `Look at this` + `video/mp4` → `attachment.mp4`; unknown mimetype → `attachment`), plus a multi-line body and a body containing `/`, both of which must fall back.

## 2. Use it for open and save

- [x] 2.1 Change `neoment-media--attachment-file-name` to return `<effective-id>` + `(neoment-media-attachment-file-name attachment (neoment-message-content message))`. Verify with the existing `neoment-media-open-attachment` test (still `$fdoc.pdf`) and a new ERT test: opening an `m.video` message with `:content "clip.mov"`, no `:filename` and `:mimetype "video/quicktime"` passes a path ending in `clip.mov` to `neoment-on-open-attachment-function`, and one with `:content "Look at this"` and `:mimetype "video/mp4"` passes a path ending in `attachment.mp4`.
- [x] 2.2 In `neoment-room-save-attachment`, use `neoment-media-attachment-file-name` (with the message body) for the default `filename` instead of `(or :filename "attachment")`. Verify with an ERT test that stubs `read-file-name` and checks the offered default is `clip.mov` for a message with no `filename` and body `clip.mov`.
- [x] 2.3 Leave the user-facing `Fetching/Opening attachment <f>...` messages and the image buffer name using `:filename` as today. Verify that the existing tests in `test/neoment-media-test.el` and `test/neoment-room-test.el` still pass unchanged.

## 3. Integration checks

- [x] 3.1 Run `make test` and `make lint` and verify both succeed with no new warnings.
- [ ] 3.2 Manual check: in the bridged Telegram room, press `o` on the `video-output-….mov` message and verify the file in `<cache>/neoment/media/` ends in `.mov` and opens in the video player, not the text editor.
