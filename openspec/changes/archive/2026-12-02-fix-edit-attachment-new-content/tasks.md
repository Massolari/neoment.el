# Tasks

## 1. Build the attachment inside `m.new_content`

- [x] 1.1 In `neoment-compose-message-content` (`neoment-compose.el`), move the `(when attachment ...)` block so it runs on the text content after `m.mentions` is added and before the `(if replace ...)` wrapper, keeping its `copy-alist`. The edit's outer content stays `msgtype` `m.text`, `body` `"* "`+body, `m.new_content`, top-level `m.mentions`, `m.relates_to`. Update the docstring to say that with REPLACE the attachment goes in `m.new_content`. Verify the existing `test/neoment-compose-test.el` cases (plain attachment, edit, "Every payload serialises") still pass unchanged with `make test`.
- [x] 1.2 Add an ERT test in `test/neoment-compose-test.el` for `(neoment-compose-message-content "new caption" :replace "$m" :attachment '(:filename "r.pdf" :url "mxc://s/f" :mimetype "application/pdf" :size 10))`: `m.new_content` has `msgtype` `m.file`, `body` `new caption`, `filename` `r.pdf`, `url` `mxc://s/f`, `info` `((mimetype . "application/pdf") (size . 10))`; the outer content has `msgtype` `m.text`, `body` `* new caption`, `m.relates_to` `((rel_type . "m.replace") (event_id . "$m"))` and no `filename`, `url` or `info` keys (check with `assq`). Repeat the outer-content checks with an `image/png` attachment (inner `msgtype` `m.image`). Verify with `make test`.
- [x] 1.3 Add an ERT case for an edit whose attachment has no mimetype or size: `m.new_content.msgtype` is `m.file`, `m.new_content.info` is `((mimetype . :null) (size . :null))`, and `neoment-json-encode` of the content returns a string. Verify with `make test`.
- [x] 1.4 Add a round-trip ERT case in `test/neoment-events-test.el` (reusing its edit-event helpers): an edit event whose content is the output of `neoment-compose-message-content` with `:replace` and an attachment, applied to a shown message, leaves that message with the new caption and the new attachment's `mxc` URL and filename. Verify with `make test`.

## 2. Checks

- [x] 2.1 Run `make test`, `make compile` and `make lint`. Verify all pass with no new warnings.
