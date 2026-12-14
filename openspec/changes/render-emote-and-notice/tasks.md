# Tasks

## 1. Notice face

- [x] 1.1 Add `defface neoment-notice '((t :inherit shadow))` to `neoment-faces.el` with a docstring saying it is for `m.notice` (bot) message bodies; verify `make lint` passes (checkdoc, byte-compile)

## 2. Emote and notice body lines

- [x] 2.1 In `neoment-room--message-lines`, collect body lines separately from reply-quote lines; when the message has no attachment and msgtype `m.emote`, prepend a `neoment-decoration` `* <display name> ` (name in `neoment-room--sender-face`) to the first styled body line; when msgtype is `m.notice`, add `neoment-notice` to each body line with `add-face-text-property … t` (append), before ` (edited)` is added. Verify with new ERT tests in `test/neoment-room-test.el` for the spec scenarios "Emote shows the sender prefix" (displayed line and face of the name), "Multi-line emote", "Formatted emote keeps its styling", "Emote that replies to a message", "Edited emote", "Notice is muted", "Plain text is not muted", "Notice with markdown keeps its styling" and "Notice that replies to a message"
- [x] 2.2 Add ERT tests driven through `neoment-events-handle` (not hand-built messages) for "Edit turns an emote into text", "Edit turns a notice into text" and "Redacted emote", and a thread-buffer render test for "Emote in a thread buffer"; verify they pass with `make test`
- [x] 2.3 Add a copy test: in a rendered room buffer, copy the emote line and verify the kill ring receives `waves` (scenario "Copy an emote line"); also verify `n` lands point on `*` and `C-f` moves the cursor

## 3. Emote reply quotes

- [x] 3.1 In the reply-quote branch of `neoment-room--message-lines`, when the replied message has msgtype `m.emote` and no attachment, insert a decoration `* <name> ` after `┃ ` on its first quoted line; verify with ERT tests for "Reply to an emote" and "Reply to a notice" (quote has no `neoment-notice` face)

## 4. Integration

- [x] 4.1 Run `make test` and `make lint`, and `openspec validate render-emote-and-notice --strict`; all pass
