# Tasks

## 1. Pin image and sticker size when reading events

- [x] 1.1 In `test/neoment-events-test.el`, extend `neoment-events-attachment-malformed-info` (or add a test next to it) for the matrix-events scenarios. "Well-formed info": an `m.image` with `info` `{mimetype, w:10, h:20, size:300}` gets `:size` 300. "Sticker keeps its size": an `m.sticker` with `info.size` 42 gets `:size` 42. "Malformed size and duration": an `m.image` whose `info.size` is `"1"`, `-1`, `1.5` or `:false` gets no `:size`, and `0` is kept. Verify with `make test`. These should pass without code changes, since ab0f88f already keeps image `:size`. If one fails, fix the `image` branch of `neoment-events--attachment` (`neoment-events.el`).

## 2. Leave out unknown mimetype, size and an empty info when sending

- [x] 2.1 In `neoment-compose--attachment-info` (`neoment-compose.el`), add `mimetype` only when `(stringp (plist-get attachment :mimetype))` and `size` only when `(natnump (plist-get attachment :size))`. Never add `:null`. Keep the order mimetype, size, w, h, duration, thumbnail_url, thumbnail_info, and return nil when no key is added. Update its docstring. Verify with `make compile` and no new warnings.
- [x] 2.2 In `neoment-compose-message-content`, add the `(info . ...)` pair only when `neoment-compose--attachment-info` returns non-nil, so that nil is never written as `{}`. Update the docstring sentence that says ":mimetype and :size, each sent as null when missing", and the `neoment-compose--attachment` docstring if it needs it. Verify with `make compile` and `make lint`.
- [x] 2.3 Update `test/neoment-compose-test.el`. `neoment-compose-edit-attachment-without-info` (line ~964) should expect no `info` key in `m.new_content` and no `null` in `neoment-json-encode`. The thumbnail-without-mxc case in `neoment-compose-attachment-info-dimensions-thumbnail` (line ~1006) should expect no `info` key. Add tests for the message-compose scenarios "Unknown size is left out" (no size, plus a stale size such as `"5"` or `-1`), "Unknown mimetype is left out" (no mimetype, plus a non-string such as `3`) and "Attachment with no known info". Verify that the new tests fail before 2.1/2.2 and pass after, with `make test`.
- [x] 2.4 Update `test/neoment-actions-test.el`. `neoment-actions-forward-stale-attachment-info` (line ~425) should expect no `info` key and no `null` in the encoded request JSON. `neoment-actions-edit-file-stays-file` (line ~903) should expect `info` `((mimetype . "application/pdf"))`. Add forward tests for the message-actions scenarios "Forward image keeps its size": an `m.image` event with `info` `{mimetype:"image/png", size:2048}` sends `size` 2048. "Forward image without a size": `info` `{mimetype:"image/png"}` sends no `size` key. "File without a size": the edit and forward variants. Verify with `make test`.

## 3. Integration check

- [x] 3.1 Run `make compile`, `make lint` and `make test`, and confirm everything passes. Grep the sources for `:null` in `neoment-compose.el` and confirm that none is left in the attachment `info` path.
