# Tasks

## 1. Shared helper and room list

- [x] 1.1 In `neoment-client.el`, "Messages" section, add `neoment-message-attachment-label (message)` (design.md, decision 1): nil without attachment; non-empty `:filename`; else `Sticker` for a sticker; else `Image`/`Audio`/`Video`/`Location` by `:type`, `File` otherwise. Verify with `make compile`.
- [x] 1.2 In `neoment-rooms.el`, make the attachment branch of `neoment-rooms--preview-lines` use `<icon> (neoment-message-attachment-label message)` and delete `neoment-rooms--attachment-label` (decision 2). Verify `neoment-rooms-preview-attachment-label` in `test/neoment-rooms-test.el` still passes with `make test`, and `make compile lint` passes.

## 2. Notification body

- [x] 2.1 In `neoment-notify.el`, `neoment-notify-room-counts-changed`, send the content when non-empty, else `(neoment-message-attachment-label msg)`, else `""` (decision 3). Verify with `make compile lint`.
- [x] 2.2 In `test/neoment-notifications-test.el`, add `neoment-notif-attachment-body` (comment `;; ... (#277).`) using `neoment-notif-decision-test` and `neoment-notify-add-candidate` with messages of content `""`: a sticker (`is-sticker` t, `(:type image)`) sends `("[dev] Alice" "Sticker")`; `(:type video :filename "")` sends `Video`; `(:type image :filename "cat.png")` sends `cat.png`; content `"look"` with an attachment sends `look`. Verify with `make test`.

## 3. Integration

- [x] 3.1 Run `make compile lint test`; all pass.
