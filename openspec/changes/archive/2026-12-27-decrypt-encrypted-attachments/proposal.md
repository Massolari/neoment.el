# Proposal

## Why

Since #359 encrypted messages are readable, but the files in them are not: their events carry a `file` object instead of a `url`, and what the server stores is ciphertext. An image sent from Element shows as a line of text with its file name. This change (issue #360, step 1d of #353) opens these files like any other attachment.

## What Changes

- The helper gets the command `decrypt_attachment`: it checks the SHA-256 hash of a downloaded file and writes the decrypted file. The protocol version becomes 4, so an older helper is refused with the existing message and has to be built again.
- A message, sticker or edit with a usable `file` object has an attachment. It gets the bubble, the inline image, the audio player, the room list preview and the notification text of a plain one.
- `o`, `O`, `s`, `z`, `+` and `-` work on it from point, in room, thread and preview buffers.
- Video and location thumbnails come from `thumbnail_file` when there is one. The server is never asked for a thumbnail.
- A wrong hash, a helper that is off or crashes, or a full disk is shown as an error and leaves no file. An inline image that failed is not fetched again at each render.
- `w` refuses an encrypted attachment: sent as it is, nobody could open it, and with its key the server could.
- Downloads in flight are forgotten at logout too. Until now such a file could not be downloaded again in the same Emacs.
- **Privacy:** decrypted files are stored in the media directory with mode 0600 and stay there, as the issue asks and like any download. The README says so.

Out of scope: sending encrypted attachments (#364), forwarding them (needs a decrypted copy to be uploaded), and removing old files from the media directory.

## Capabilities

### New Capabilities

None. `media-attachments` owns downloads, `matrix-encryption` the helper.

### Modified Capabilities

- `matrix-encryption`: the command `decrypt_attachment`, protocol version 4, and decrypted files as the exception to "nothing decrypted on disk".
- `media-attachments`: download and decryption of encrypted files, their names, failures, thumbnails and inline images, and downloads at logout.
- `matrix-events`: attachments, thumbnails and edits with a `file` object.
- `message-actions`: forward and edit of messages with an encrypted attachment.

## Impact

- Rust: `crypto/src/protocol.rs`, `crypto/tests/process.rs`, `crypto/Cargo.toml` and `Cargo.lock` (version 0.4.0, no new dependency).
- Elisp: `neoment-events.el`, `neoment-media.el`, `neoment-decrypt.el`, `neoment-crypto.el`, `neoment-room.el`; docstrings in `neoment-compose.el` and `neoment-config.el`; `README.md`.
- Tests: `test/neoment-media-test.el`, `test/neoment-decrypt-test.el`, `test/neoment-crypto-test.el`, `test/neoment-events-test.el`, `test/neoment-encryption-test.el`, `test/fake-crypto-helper.sh`.
- Server: no new kind of request, only the existing media download.
