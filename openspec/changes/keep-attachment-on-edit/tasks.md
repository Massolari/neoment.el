# Tasks

## 1. Optional attachment info in sent content

- [x] 1.1 In `neoment-compose-message-content` (`neoment-compose.el`), append to `info` `w` (`:width`), `h` (`:height`), `duration` (`:duration`), and, when `:thumbnail` has an mxc `:mxc-url`, `thumbnail_url` plus `thumbnail_info` with only its present `w`/`h`/`mimetype`, each only when present in the attachment plist (design.md decision 5). Keep `mimetype`/`size` always present (null when missing). Update the docstring and the `neoment-compose--attachment` docstring. Verify with tests in `test/neoment-compose-test.el` for the message-compose scenarios "Uploaded file has only mimetype and size" (exact `info` keys) and "Attachment with dimensions and a thumbnail" (also through `neoment-json-encode`, with no `{}` values). Existing attachment tests still pass.

## 2. Shared conversion of a timeline attachment

- [x] 2.1 Add `neoment-room--compose-attachment (attachment &optional body)` to `neoment-room.el` (design.md decisions 2 and 3): nil without a valid mxc `:mxc-url`; otherwise the compose plist with `:url` set to the mxc, keeping only valid values (string filename/mimetype, natnum size/duration, positive-integer width/height, thumbnail only with an mxc url and its valid fields), and BODY as `:filename` when there is no non-empty string filename and `neoment-room-filename-p` accepts BODY for the mimetype. Verify with unit tests in `test/neoment-actions-test.el` covering a full video attachment, a location (nil), malformed saved values (`:width "640"`, `:duration -1`, filename `5`), and the BODY fallback both ways (`cat.png` vs `look at this`).
- [x] 2.2 Make `neoment-room-forward` use the helper (with no BODY). Verify the existing forward tests (`neoment-actions-test.el`, including "Forwarding ignores stale attachment info") still pass, and add the message-actions scenario "Forward image keeps its dimensions".

## 3. Edit keeps the attachment

- [x] 3.1 In `neoment-room-edit`, after the ownership check, show `Location messages cannot be edited` (via `neoment-notify--error`) for an attachment of type `location`. Otherwise pass `:attachment (neoment-room--compose-attachment (neoment-message-attachment message) (neoment-message-content message))` to `neoment-compose-open`. Verify with tests in `test/neoment-actions-test.el`: "Edit own location message", plus `neoment-compose-open` receiving the expected attachment for an image message and no attachment for a text message (extend `neoment-actions-compose-entry-points` or add a new test).
- [x] 3.2 In `neoment-compose-open` (`neoment-compose.el`), in edit mode with an attachment whose `:filename` equals the message content, insert nothing (design.md decision 4). Update the docstring. Verify with tests for the message-compose scenarios "Edit of an attachment with a caption" and "Edit of an attachment without a caption", and that the buffer name ends with ` with the attachment a.png*` ("Edit names the attachment").
- [x] 3.3 Add end-to-end tests that open the edit from the room buffer, set the compose text and run `neoment-compose-send-and-close`, capturing the sent content. They cover the message-actions scenarios "Edit an image caption", "Edit a file message keeps it a file", "Edit a message whose earlier edit lost the attachment" (a message built by `neoment-events` from an edit whose `m.new_content` is `m.text`), "Old-style attachment with its name in the body", "No filename and a real caption", and the message-compose scenario "Remove a caption". Verify with `make test`.

## 4. Review fixes (PR #147)

- [x] 4.1 Parse `w`/`h` for videos and the thumbnail for images in `neoment-events--attachment`, with the same validation, so an edit or forward sends them again. Verify with events tests; the timeline display is unchanged (it uses an image's own size and a video's thumbnail).
- [x] 4.2 Add end-to-end tests: editing a video event keeps `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info`; forwarding an image keeps its thumbnail.
- [x] 4.3 Make `neoment-room--attachment-bubble` treat an empty `:filename` as none, like `neoment-room--compose-attachment`, with a test.
- [x] 4.4 Use `neoment-events-mxc-p` for the thumbnail url in `neoment-compose--attachment-info` (compose now requires `neoment-events`, which does not require compose).
- [x] 4.5 Spec: modify "Edit with an attachment" to name the optional `info` fields, shorten "Forward" and "Attachment message" under 500 characters, add scenarios for the video size, the image thumbnail and the empty filename bubble.
- [x] 4.6 Note in design.md Risks the unparsable `geo_uri` location edit and the `"size": null` of images cached before this change.

## 5. Integration

- [x] 5.1 Run `make compile lint test` and verify everything passes with no warnings.
- [x] 5.2 Run `openspec validate keep-attachment-on-edit` and verify it reports no errors.
