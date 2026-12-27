# Design

## Context

See proposal.md for the motivation, and the archived `2026-12-27-decrypt-encrypted-events` for the helper and the decryption of events. Facts checked in the code and in the published sources of matrix-sdk-crypto 0.21.0 and ruma-events 0.36.0:

**Neoment**
- `neoment-events--attachment` and `neoment-events--content-attachment` read `url`, and `neoment-events--thumbnail` reads `info.thumbnail_url`. Nothing else in the client reads these fields of a message. A message with only `file` has no attachment, so its `body` is shown as text.
- Six places use the attachment's `:mxc-url`: opening (`neoment-media--fetch-attachment`), `neoment-room-image-open`, `neoment-room-save-attachment` and `neoment-media-add-images` download it; `neoment-room--compose-attachment` (forward and edit) and `neoment-compose--attachment-info` send it. Notifications, the room list, quotes and the preview buffer use the other fields or these same commands.
- All downloads go through `neoment-media-download`, which merges requests for one file in `neoment-media--downloads`, writes `<path>.part` and renames it. The file name holds a hash of the mxc URL only.
- That table is cleared by `neoment-http-shutdown`, which runs only on quit. After a logout the callback of a running request is dropped and its entry stays, so the file is never downloaded again.
- Inline images are asked for again at each render, also after a failure. The client uses the full image for images and the thumbnail for videos and locations, and has no request for `/thumbnail/`.
- `neoment-crypto-stop` drops requests without calling them back; `neoment-crypto--exited` calls them back with an error after the status changed. `neoment-decrypt.el` already turns both into one `lost` for events.
- The attachment of a message with the `encrypted` slot is never written to `cache.json`.

**The libraries**
- `AttachmentDecryptor::new(reader, MediaEncryptionInfo)` is a `Read` that decrypts while it hashes. The hash is compared at the end of the input, as an I/O error without an OS error code. So plaintext is given out before it was checked.
- `MediaEncryptionInfo` is read from the `file` object: it needs `v`, `iv`, `hashes` and a `key` with `kty`, `key_ops`, `alg`, `k` and `ext`. Its errors quote values. It needs no `OlmMachine`.
- A `file` wins over a `url` next to it, as in ruma and Element.

## Goals / Non-Goals

**Goals:**
- One place decides whether something is encrypted, and one place downloads it, so that no caller can show or send ciphertext by mistake.
- A decrypted file is trusted only after its hash was checked.

**Non-Goals:**
- Managing the size or the age of the media directory.
- Using a thumbnail for images: the full image is shown, as for plain ones.
- Files so large that decrypting them takes more than 30 seconds (several GB).

## Decisions

### 1. The command `decrypt_attachment` and protocol version 4

Arguments: `file` (the object of the Matrix specification), `source` (the ciphertext) and `target` (the file to create). Result: `{}`.

| Code | When | Text |
| --- | --- | --- |
| `wrong_hash` | the hash differs | `The file is damaged or was changed on the server` |
| `file_error` | a file cannot be opened, read or written | `Could not decrypt the file: <error of the system>` |
| `bad_request` | `file` or a path is malformed | the existing text |

- The target is synced before the success is reported, since some file systems report a failed write only then.
- The source is opened first, then the target with `create_new`, so nothing is overwritten and no link is followed. Its mode is 0600 by the umask 077 that the helper inherits; Emacs sets it again.
- A loop with a 64 KiB buffer copies, so read errors and write errors can be told apart: a read error without an OS error code is the wrong hash. On any error the target is closed and removed.
- `store_error` is not used, as Emacs restarts the helper on it.
- The command needs no open key store, like `generate_passphrase`. Emacs still asks for a ready helper, see decision 4.
- It runs in the loop of the helper like every other command. AES and SHA-256 take about a second for 100 MB, and servers limit uploads to about that. A thread per file, or a second helper process, would keep sync going meanwhile but needs replies out of order or a second process to manage. Left out until it is a problem.

### 2. The attachment knows that it is encrypted

A new `neoment-events--media-source` takes an object and its two keys (`url` and `file`, or `thumbnail_url` and `thumbnail_file`) and returns the mxc URL and the encryption, or nil. The three functions above use it. The attachment and thumbnail plists keep `:mxc-url` and `:url` and get `:encryption`, a plist `(:key K :iv IV :sha256 HASH)`, with padding removed. Stickers, edits (live, pending, bundled), quotes and filled placeholders all go through these functions and need no change.

- Everything is checked here: `v`, `alg` and the length and alphabet of the three values. So an unusable `file` gives no attachment, as an unusable `url` does, and an edit cannot replace a working attachment by it.
- Only the three values are kept, and the object for the helper is built from them. That survives the round trip through `cache.json` (for a `file` in an event sent in the clear), and spares clients that leave out `ext` or `key_ops`.
- An unusable `file` next to a `url` gives nothing instead of the `url`: that would be ciphertext, or something the server put there. An empty object counts as absent, since it is parsed to the same value as `null` and `[]`.
- A `file` in an event that was sent in the clear works too. It protects nothing, but bridges and forwards make such events.

### 3. File names include the key

`neoment-media--file-name` hashes the mxc URL, and for an encrypted file also key, IV and hash, joined by newlines (none of them can hold one). With the URL alone, anyone could send the same URL as a plain `url`, or with a wrong key, and the file stored for that would be shown for the real message; the server could replace a file without its hash being checked. The names of plain files do not change. The hash gives nothing of the key away: it is cut from a SHA-256 over 256 random bits.

### 4. Download, decrypt, rename

`neoment-media-download` gets an optional `encryption`. A new `neoment-media--download-attachment` takes an attachment plist, and the four downloading places call it, so the encryption cannot be forgotten. The steps for an encrypted file:

1. A stored file is returned, whatever the state of the helper. A download in progress is joined.
2. When the helper is not ready, the call ends with `neoment-undecryptable-text`, without a request.
3. The ciphertext goes to `<sha256>.part`, then `neoment-decrypt-file` writes `<sha256>.plain.part`, with the SHA-256 of the final file name. The helper takes paths as UTF-8, while Emacs creates files with `file-name-coding-system`, so these names must be ASCII. The hash of the media would not do: one media can be downloaded under two names at once. Plain downloads keep `<path>.part`.
4. The ciphertext is deleted. On success the file gets mode 0600 and its final name; else it is deleted, also when the helper died before it could do that.

A file that cannot be renamed ends the download with an error. Each callback, of plain downloads too, is called on its own through `neoment-http--safe-call`, and quitting one does not stop the others.

Both partial files are in the media directory instead of the system's temporary directory: it is private, and a rename inside it is atomic.

`neoment-media--forget-downloads` deletes both partial files, and also runs on client reset. In both hooks it runs after `neoment-crypto-stop`, which waits for the helper to exit, so the helper cannot create a file afterwards. It cancels the running requests too: otherwise curl would go on writing a `.part` file after the logout, into the one of a new download of the same file. This also corrects plain downloads after a logout.

### 5. `neoment-decrypt-file`

`neoment-decrypt.el` gets a second list of requests, for files: (ENCRYPTION SOURCE TARGET CALLBACK). Only one is at the helper at a time, so events and sync go between files, and the 30 seconds of a request count for one file. Files need no keys, so they do not wait for sync responses. The callback runs once, with nil or an error plist, except after logout and quit, when `neoment-decrypt--clear` drops the lists and decision 4 cleans up.

When the status changes from `ready`, all file requests end. The one that was at the helper gets the code `crashed` when `neoment-crypto-crashed-request` names it or it timed out, the others get `lost` and the text of `neoment-undecryptable-text`. A download that was not started because the helper is not ready ends with the same `lost`. Callbacks run from the command loop, not from the filter of the helper, since `O` asks for a command. `neoment-crypto.el` gets `neoment-crypto-decrypt-file`, which sends the command and kills the helper after a timeout, as `neoment-crypto-decrypt` does.

### 6. Inline images

- A decryption that failed with any code but `lost` is remembered in a table by the hash of decision 3, and `neoment-media-add-images` skips it. A plain image that answers 404 costs little at each render; an encrypted one costs a full download, and a hostile one a crash, and five crashes turn encryption off. An image that is stored is shown although it is in the table, since a command may have failed for another file of the same media, and a successful decryption removes it. The table is cleared on client reset and quit. The commands ignore it.
- Images that ended as `lost`, or were not asked for because the helper was not ready, note their room. When the status becomes `ready`, these rooms are rendered again. They are also rendered right after the note when the helper is ready already, as `lost` is delivered later than the status changes. This cannot loop: a `lost` needs a helper that went away. Messages do this through their jobs, but an image has none.
- `neoment-media--place-image` and the rest see a file, as before.

### 7. Sending an attachment again

- **Forward.** Only unencrypted rooms can be sent to (#354), so an encrypted attachment would need its key in a plain event, which gives the file to the server, or a decrypted copy to be uploaded. The second is a feature of its own: it uploads a private file, so it needs a confirmation. `w` refuses before it asks for a room. Today it sends the file name as text, which helps nobody.
- **Edit.** Encrypted messages are refused already. An own message sent in the clear with a `file` is refused too, since the edit would replace `file` by the `url` of the ciphertext.
- `neoment-room--compose-attachment` gives nil for an encrypted attachment and leaves out an encrypted thumbnail, so that a later caller cannot leak either.

### 8. Decrypted files stay on disk

The issue asks for the media directory with mode 0600. This differs from messages, which are never written to disk decrypted: other programs need a file, and downloading and decrypting at every open would be slow. The README names the directory and says that the files stay after logout, redaction and quit, as those of plain attachments do.

## Risks / Trade-offs

- [Decrypted files stay readable for whoever reads the user's files, next to an encrypted key store] → Documented. Deleting them at quit is a small later change if wanted.
- [A file that takes over 30 seconds, or a sync response that waits that long behind it, restarts the helper] → Only with files of several GB or very slow disks. The error says so, and nothing is lost.
- [The plaintext is on disk before its hash was checked] → Under a partial name that nothing opens, and deleted on a mismatch.
- [The same image is downloaded once for display and once for opening, as the names differ] → As for plain images today.
- [Rust is verified in GitHub Actions only: no cargo on the development machine] → As in #359. `Cargo.lock` changes only in the version of the crate, by hand.

## Migration Plan

Users build the helper again; until then `The encryption helper speaks protocol 3, but Neoment needs 4` is shown and encrypted messages say that encryption is off. Stored media and `cache.json` keep their formats.
