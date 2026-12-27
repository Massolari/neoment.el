# Proposal

## Why

Neoment sends text messages encrypted (#362) but still refuses to react, edit, send stickers, vote or end a poll in an encrypted room, so these need another client. This change (issue #363, step 2b of #354) sends them through the same pipeline.

## What Changes

- In an encrypted room, `a`, `A`, `RET` on a reaction bubble, `e`, `S`, `RET` and `Q` on a poll, and "End poll" work when the helper is ready. The events are sent as `m.room.encrypted`, with `m.relates_to` in the clear.
- The user's own decrypted messages can be edited. Until now `e` refused every message that was sent encrypted. A placeholder, or a message with an encrypted attachment, still cannot be edited.
- When the helper is not ready, these commands say why, as `RET` and `r` do. A failure on the way is shown as the command's normal error, and nothing is sent in plaintext.
- Only attachments stay refused in encrypted rooms (#364): uploading, forwarding, and editing the caption of a file. The text becomes `This room is encrypted; Neoment cannot send attachments in it yet`.
- Redactions, state events, receipts and typing notices stay unencrypted, as the Matrix specification requires.

Out of scope: attachments (#364), and creating polls. The issue lists poll starts, but Neoment has no command that creates a poll.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-encryption`: which events are encrypted, what stays readable of them, and what is still refused.
- `message-actions`: reacting, editing, stickers and poll commands in an encrypted room.
- `message-compose`: the send key for an edit in an encrypted room.
- `continuous-integration`: which changes run the checks of the helper. The spec named only `neoment-crypto.el`, but the workflow also runs for the other files that the test with the real helper uses, now including `neoment-compose.el` and `neoment-room.el`.

## Impact

- Elisp: `neoment-encrypt.el`, `neoment-compose.el`, `neoment-room.el`, `neoment-client.el` (one text), `neoment-media.el` (two calls), their tests, the README and the Purpose of `matrix-encryption`.
- CI: `crypto.yml` also runs for `neoment-compose.el` and `neoment-room.el`.
- The helper does not change: no new protocol, version or release.
