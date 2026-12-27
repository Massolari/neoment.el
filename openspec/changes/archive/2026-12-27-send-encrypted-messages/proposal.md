# Proposal

## Why

Neoment reads encrypted rooms but refuses to write in them, so every answer needs another client. This change (issue #362, step 2a of #354) sends text messages, replies and thread replies encrypted, and builds the send pipeline that #363 (reactions, edits, stickers, polls), #364 (attachments) and #365 (creating encrypted rooms) reuse.

## What Changes

- In an encrypted room `RET`, `r`, `t`, `y` and forwarding a text message work. The message is encrypted by the helper and sent as `m.room.encrypted`; the local echo shows its state as in any other room.
- Before a message is encrypted, the room key is shared with every device of the room's members. Neoment fetches the full member list and the encryption settings of the room for this, and keeps them current.
- **Never plaintext:** a missing, stopped, failing or crashed helper, a failed key request or missing room state fails the send. The message stays in the timeline as not sent, for `y` or `k`.
- A message sent to a room that turns out to be encrypted, or becomes so while the send waits, is now encrypted instead of refused.
- **Safer plaintext:** a room counts as unencrypted for sending only while sync is up to date. Otherwise, such as right after a restart from the cache or after the computer slept, its encryption is asked for again first. Today a room that was encrypted meanwhile could get a plaintext message.
- Edits, reactions, stickers, votes, poll ends and attachments stay refused in encrypted rooms, with a new text: `This room is encrypted; Neoment can only send text messages and replies in it for now`.
- When the helper is not ready, writing in an encrypted room is refused with the reason.
- **BREAKING for the helper:** new command `encrypt`, protocol version 5, helper version 0.5.0. An older helper is refused with the existing message until `M-x neoment-crypto-install` is run again.

Out of scope: #363, #364, #365, verification and the choice of devices (#355).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-encryption`: encrypting and sending messages, room key sharing, members and settings used for it, refusals and failures; the check before plaintext is sent.
- `message-compose`: the send key, the local echo and sending again in encrypted rooms.
- `message-actions`: which commands work in an encrypted room; forwarding to one.

## Impact

- Rust: `crypto/src/protocol.rs`, `Cargo.toml`, `Cargo.lock`, tests. No new dependency.
- Elisp: new `neoment-encrypt.el`; `neoment-crypto.el`, `neoment-http.el`, `neoment-client.el`, `neoment-events.el`, `neoment-sync.el`, `neoment-compose.el`, `neoment-room.el`, `neoment-moderation.el`.
- New requests: `GET /rooms/{id}/members`, the states `m.room.encryption` and `m.room.history_visibility`, `/keys/query`, `/keys/claim`, `/sendToDevice`, and `PUT /rooms/{id}/send/m.room.encrypted/{txn}`.
- Release: `crypto-v0.5.0` has to be tagged right after the merge. Until then the helper cannot be installed or updated for the new protocol, and reading encrypted messages stops too.
