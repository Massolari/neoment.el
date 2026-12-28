# Proposal

## Why

Neoment reads encrypted attachments (#360) and sends every other message encrypted (#362, #363), but refuses to upload a file to an encrypted room, so this needs another client. This change (issue #364, step 2c of #354) encrypts the file before it is uploaded and sends its key inside the encrypted message.

## What Changes

- `u` and `U` work in an encrypted room when the helper is ready. The file is encrypted on the user's computer, only the ciphertext is uploaded, without the file name or type, and the message has a `file` object instead of `url`. The caption, thread, retry (`y`) and discard (`k`) work as for any message.
- When the room's encryption is not known, it is asked for before anything is uploaded, as now. When the file cannot be encrypted, nothing is uploaded and the reason is shown.
- The caption of the user's own encrypted attachment can be edited (`e`), and an encrypted attachment can be forwarded (`w`) to another encrypted room. Both send the same `file` object, and the encrypted thumbnail as `thumbnail_file`, without a new upload. Forwarding to a room that is not encrypted is refused, since it would give the key to the server.
- A message whose file is *not* encrypted stays refused in an encrypted room: forwarding a file from an unencrypted room, editing the caption of a file from before the room was encrypted, and sending a file that was uploaded just before the room became encrypted. The text becomes `This room is encrypted, but the file of this message is not`.
- Forwarding a location (`w`) is refused in every room with `Location messages cannot be forwarded`. Before, an unencrypted room got only its text, without the coordinates.
- Temporary files of an upload are always deleted. Today the PNG of `U` stays in the temporary directory after a successful upload and after a failed one.
- The helper gets the command `encrypt_attachment`, so the protocol becomes 6 and the helper 0.6.0. **BREAKING** for users of encryption: they run `M-x neoment-crypto-install` again; until then Neoment says so and works without encryption.

Out of scope:
- Making thumbnails. Neoment makes and uploads none in any room, so there is none to encrypt when a file is uploaded; the issue's `thumbnail_file` applies when an attachment is sent again.
- Uploading a file again to forward it between encrypted and unencrypted rooms.
- Avatars, which are public and stay unencrypted, and stickers, which are public images of a pack.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `matrix-encryption`: attachments are encrypted instead of refused, the new helper command, and where the key of a file may go.
- `media-attachments`: uploading a file or the clipboard image to an encrypted room, and the temporary files.
- `message-compose`: the content of a message with an encrypted attachment, the send key and sending again.
- `message-actions`: `u`, `U`, `e`, `y` and `w` with attachments in encrypted rooms.

## Impact

- Helper: `crypto/src/protocol.rs`, `Cargo.toml` and `Cargo.lock` (version only, no new dependency).
- Elisp: `neoment-crypto.el`, `neoment-decrypt.el`, `neoment-encrypt.el`, `neoment-media.el`, `neoment-compose.el`, `neoment-room.el`, `neoment-client.el` (one text), and their tests.
- `README.md`, and the Purpose of `matrix-encryption` and `media-attachments`.
- A new release `crypto-v0.6.0` is needed right after the merge.
