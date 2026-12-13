# Tasks

## 1. Record the msgtype on messages

- [x] 1.1 Add a `msgtype` slot to `neoment-message` in `neoment-client.el` (next to `is-sticker`, commented "msgtype string of the version shown, or nil") and verify `make compile` passes.
- [x] 1.2 In `neoment-events-event-to-message` (`neoment-events.el`), set `:msgtype (neoment-events--string (alist-get 'msgtype source))` (design.md decision 1). Add tests in `test/neoment-events-test.el` for the matrix-events scenarios "Emote message", "Non-string msgtype" and "Fetched event with a bundled replacement".
- [x] 1.3 Make the slot follow versions (design.md decision 2): set it in `neoment-events--apply-new-content` from `m.new_content`, add `:msgtype` to the plist built by `neoment-events--save-original` (and to the `original` slot comment in `neoment-client.el`), and restore it in `neoment-events--restore-original`. Add tests for "Edit changes the msgtype" and "Reverting an edit restores the msgtype" (tracked room, redaction of the only edit), and verify the existing edit and revert tests still pass.
- [x] 1.4 Save the slot as `msgtype` in `neoment-storage--message-to-json` (string or `:null`) and read it in `neoment-storage--message-from-json` only when it is a string (design.md decision 3). Add tests next to the `is_sticker` storage tests in `test/neoment-events-test.el` for "Cache round trip" and "Cache written before the msgtype was saved".

## 2. Send the msgtype in edits

- [x] 2.1 Add a `msgtype` keyword to `neoment-compose-message-content` and `neoment-compose-send` (`neoment-compose.el`), forwarded unchanged by the latter. Without an attachment, when it is `"m.emote"` or `"m.notice"`, use it instead of `"m.text"` in the content and, with REPLACE, in the outer fallback (design.md decisions 4 and 5). Update both docstrings. Add tests in `test/neoment-compose-test.el` for the message-compose "Edit msgtype" scenarios: "Edit of an emote", "Edit of a notice", "Edit of a message with another or no msgtype" (`m.text`, `org.example.custom`, nil) and "Attachment msgtype wins". Verify the existing "Edit event" and "Edit with an attachment" tests still pass unchanged.
- [x] 2.2 In `neoment-compose-send-and-close`, pass `:msgtype (and editing (neoment-message-msgtype message))` to `neoment-compose-send`. Verify with a test that a reply (not an edit) to an emote is still sent as `m.text`.
- [x] 2.3 Add end-to-end tests in `test/neoment-actions-test.el`, modelled on `neoment-actions-edit-image-caption`: build messages with `neoment-events` from real events, press `e` in the room buffer, set the compose text, run `neoment-compose-send-and-close` and capture the sent content. Cover the message-actions scenarios "Edit an emote", "Edit a notice", "Edit an emote edited before", "Edit a cached emote" (message loaded through `neoment-storage-load-cache-json`) and "Edit a text message".

## 3. Integration

- [x] 3.1 Run `make compile lint test` and verify everything passes with no warnings.
- [x] 3.2 Run `openspec validate keep-msgtype-on-edit --strict` and verify it reports no errors.
