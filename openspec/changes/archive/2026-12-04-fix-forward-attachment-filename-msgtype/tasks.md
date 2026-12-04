# Tasks

## 1. Compose: msgtype from the attachment type, optional filename

- [x] 1.1 In `neoment-compose.el`, change `neoment-compose-msgtype` to `(mimetype &optional type)`. TYPE `image`/`video`/`audio`/`file` maps to `m.image`/`m.video`/`m.audio`/`m.file`. Any other TYPE (nil, `location`, a string) falls back to the mimetype logic. Update the docstring. Verify with new assertions in the msgtype test in `test/neoment-compose-test.el`: `(neoment-compose-msgtype nil 'image)` is `"m.image"`, `(neoment-compose-msgtype "image/png" 'file)` is `"m.file"`, `(neoment-compose-msgtype "video/mp4" 'location)` is `"m.video"`, `(neoment-compose-msgtype "video/mp4" "m.image")` is `"m.video"`, and the existing assertions still pass.
- [x] 1.2 In `neoment-compose-message-content`, pass `(plist-get attachment :type)` to `neoment-compose-msgtype`. Append `(filename . ...)` only when the filename is a non-empty string. Mention `:type` and the optional filename in the docstrings of `neoment-compose-message-content` and `neoment-compose--attachment`. Verify with new tests: an attachment `(:type image :url "mxc://s/a")` gives msgtype `m.image`, and the content has no `filename` key; `(neoment-json-encode content)`, or `json-serialize`, does not contain `"filename"`; an edit with such an attachment has no `filename` in `m.new_content`; an attachment with filename `""` or `5` has no `filename` key.

## 2. Forward: pass the type through, clean up the filename

- [x] 2.1 In `neoment-room-forward` (`neoment-room.el`), add `:type (plist-get attachment :type)` to the forwarded plist. Pass `:filename` only when it is a string; the compose layer drops an empty one. Verify with new tests in `test/neoment-actions-test.el`: forwarding an attachment `(:type image :mxc-url "mxc://s/pic")` with no mimetype and no filename sends msgtype `m.image`, and the sent JSON alist has no `filename` key; a saved filename `5` is left out without an error.
- [x] 2.2 Check that the existing `neoment-actions-forward` and `neoment-actions-forward-stale-attachment-info` tests still pass unchanged. The stale test uses `:type file`, so it still expects `m.file`.

## 3. Verification

- [x] 3.1 Run `make test` and `make lint` (checkdoc, package-lint) and `make compile` in the worktree, and verify they all pass with no new warnings.
