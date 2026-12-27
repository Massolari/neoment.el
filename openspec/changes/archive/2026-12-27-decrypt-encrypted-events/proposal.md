# Proposal

## Why

Since #358 the encryption helper receives and stores room keys, but encrypted messages are still shown as placeholders. This change (issue #359, step 1c of #353) uses the keys: encrypted rooms become readable. It is the first step of end-to-end encryption that users see.

## What Changes

- The helper gets the command `decrypt`. The protocol version becomes 3, so an older helper is refused with the existing message and has to be built again.
- An encrypted event shows `Decrypting…` for a moment and is then replaced in place by the real message, sticker or poll. Encrypted edits, reactions and poll votes are applied. This holds for sync, history, missing messages, the messages around an event, threads and room previews, in any order of arrival and decryption.
- An event that cannot be decrypted says why. It is decrypted again when its key arrives, and when the helper starts again.
- Quotes of messages that are not loaded, the pinned messages list and the thread list show the decrypted text when the key is there.
- The room list preview and desktop notifications show the decrypted text, else `Encrypted message`. A notification waits for the decryption, and there is never a second one.
- Encrypted edits, reactions and poll votes no longer cause a `New notification`.
- `V` shows the encrypted event and, under a label, what was decrypted.
- **Privacy:** decrypted text is never written to `cache.json`. After a restart the preview of an encrypted message is `Encrypted message` until the room is opened or gets a new message. Errors in encrypted rooms name the kind of error only.
- An event whose key belongs to another user than its sender is not shown.

Out of scope: encrypted attachments (#360), trust indicators (#355), sending, keys from before this session (#356), encrypted call events, and finding mentions in encrypted messages for notifications: the server's notification counts still decide.

## Capabilities

### New Capabilities

None. `matrix-encryption` owns decryption.

### Modified Capabilities

- `matrix-encryption`: placeholder texts, decryption, retries, what decrypted content may do, protocol version 3, and where decrypted text may go.
- `matrix-events`: encrypted edits, redaction during decryption, activity, and poll relations.
- `matrix-sync`: the report of skipped events in encrypted rooms.
- `room-timeline`: the face of a decrypted message.
- `rooms-list`: the preview of an encrypted message.
- `desktop-notifications`: the text and the moment of a notification for an encrypted message.
- `session-management`: what the cache holds of an encrypted message.
- `message-actions`: edit and forward of decrypted messages, and the raw event view.
- `url-previews`: links in decrypted messages.

## Impact

- Rust: `crypto/src/protocol.rs`, `crypto/Cargo.toml` and `Cargo.lock` (version 0.3.0; `matrix-sdk-common`, already in the lock file, becomes a direct dependency), `crypto/tests/process.rs`.
- Elisp: new `neoment-decrypt.el`; `neoment-crypto.el`, `neoment-events.el`, `neoment-client.el`, `neoment-notify.el`, `neoment-storage.el`, `neoment-sync.el`, `neoment-room.el`, `neoment-rooms.el`, `neoment-media.el`; `README.md`, `.github/workflows/crypto.yml`.
- Tests: new `test/neoment-decrypt-test.el`; `test/neoment-encryption-test.el`, `test/neoment-crypto-test.el`, `test/neoment-notifications-test.el`, `test/fake-crypto-helper.sh`.
- Server: no new requests.
