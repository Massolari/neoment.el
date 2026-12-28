# Design

## Context

See proposal.md for the motivation, and the archived `2026-12-27-send-encrypted-messages` (pipeline) and `2026-12-27-decrypt-encrypted-attachments` (files). Facts read in the code and in the source of matrix-sdk-crypto 0.21.0:

- `neoment-media--upload-and-compose` uploads the file first and then opens the compose buffer with an attachment plist. `neoment-api-check-can-send` answers whether plaintext may go to the room, fetching an unknown encryption, and gives `neoment-encrypted-room-message` when it is encrypted. The send pipeline takes the encrypted path on exactly that text.
- `neoment-media-upload` puts the file name in `?filename=` and the type in `Content-Type`, which would tell the server both.
- A timeline attachment has `:encryption (:key K :iv IV :sha256 H)`, checked by `neoment-events--media-source`. `neoment-crypto-decrypt-file` builds a `file` object from it.
- `neoment-decrypt.el` has a queue that gives the helper one file at a time and ends each file exactly once: also after a crash, a timeout, and a stop, such as when `neoment-crypto-install` replaces the helper. A stop never calls back plain `neoment-crypto-request` callers.
- `AttachmentEncryptor::new(reader)` is a `Read` with a fresh random key and IV; `finish()` gives a `MediaEncryptionInfo`, which serializes to the `file` object without `url`.
- After a client reset or `neoment-http-shutdown`, callbacks of requests in flight are never called.
- The clipboard PNG is deleted today only when the upload is refused, not after a success or a failed request.

### Audit of the upload paths

Everything found by searching for `upload`, `:body-file`, `url`, `thumbnail`, `neoment-compose-send`, `neoment-encrypt-send-event`, `yank`, `dnd`, `drag`, `voice` and `record`. `neoment-media.el` has the only request with a `:body-file`.

| Path | Today in an encrypted room | After this change |
| --- | --- | --- |
| Upload a file (`u`), also in a thread buffer | refused | encrypted, ciphertext uploaded, `file` sent |
| Upload the clipboard image (`U`) | refused | the same; the PNG is deleted too |
| Room of unknown encryption (`u`, `U`) | asked first; refused when encrypted or not known | asked first; encrypted path when encrypted, refused when not known |
| Room encrypted while the upload waits for a token | refused | nothing in plaintext is sent; encrypted path |
| Room encrypted while the plain upload is in flight | refused, no compose buffer | encrypted path; the plain copy is already on the server and is not used |
| Caption | part of the content | inside the ciphertext |
| Thread relation | – | in the clear, as for text. `u` and `U` start no reply, and `r` has no attachment, so no reply with one can be written; its content would work |
| `C-c C-c` with a plain attachment, room encrypted meanwhile | refused, buffer kept | the same |
| Send again (`y`), echo with `file` | – | the same content, encrypted again; no new upload |
| Send again (`y`), echo with `url` | refused | the same |
| Edit the caption (`e`), encrypted attachment | refused | the same `file` in `m.new_content` |
| Edit the caption (`e`), plain attachment | refused | the same |
| Forward (`w`) an encrypted attachment to an encrypted room | refused | the same `file`, no upload |
| Forward (`w`) an encrypted attachment to any other room | refused | refused |
| Forward (`w`) a plain attachment, or a sticker, to an encrypted room | refused | the same |
| Thumbnails | Neoment uploads none | `thumbnail_file` is kept by `e` and `w` |
| Dimensions, duration | not read from uploaded files, in any room | the same; kept by `e` and `w`, inside the ciphertext |
| Send a sticker (`S`) | event encrypted, public image of the pack | the same |
| Yank, drag and drop, voice messages | do not exist | – |
| Avatars: own (`neoment-profile.el`, two callers), room (`neoment-moderation.el`, file and clipboard) | plaintext | plaintext, `neoment-media-upload` unchanged |
| Image packs | only read | – |

## Goals / Non-Goals

**Goals:**
- The plain upload function is called for a message only after `neoment-api-check-can-send` allowed it, and nothing leads from the encrypted path to it.
- One shape for an encrypted file: the `:encryption` plist that the reading side has.

**Non-Goals:**
- Progress of an upload, or uploading at the time of the send. An upload that is never sent leaves a file on the server, as now.
- Files so large that encrypting them takes more than 30 seconds (several GB).
- Remote (TRAMP) files: the helper cannot open them and answers with an error. curl cannot upload them today either.

## Decisions

### 1. The command `encrypt_attachment` and protocol version 6

Arguments: `source` (the plaintext) and `target` (the file to create). Result: `{"file": {...}}`, the `file` object without `url`. Errors: `file_error` with `Could not encrypt the file: <error of the system>`, and `bad_request`.

It shares with `decrypt_attachment` the part that creates the target with `create_new`, copies in pieces, syncs, and removes the target on an error. `file_error` gets the verb. Like that command it needs no open key store and leaves the source alone.

### 2. One queue for files

The queue in the "Files" section of `neoment-decrypt.el` holds a function that starts the command instead of encryption, source and target. `neoment-decrypt-file` keeps its interface; a new `neoment-encrypt-file SOURCE TARGET CALLBACK` in `neoment-encrypt.el` uses the same queue, with `neoment-crypto-encrypt-file`. CALLBACK gets the result of the helper once, from the command loop. The error of a file whose helper went away is `the encryption helper stopped`, since the existing text speaks of decrypting.

*Alternative:* `neoment-crypto-request` alone. A stop would drop the callback, so the user would wait forever and the temporary files would stay; and large files would count against each other's timeout.

### 3. Encrypt, upload, compose

`neoment-media--upload-and-compose` becomes:

1. Ask `neoment-api-check-can-send`. No refusal: the plain upload with its guard, as now.
2. Any refusal, also of the guard and of the check after the upload, goes to one function. When it is `neoment-encrypted-room-message`, the encrypted path starts; else it is shown.
3. Encrypted path: show `neoment-encrypt-refusal` if there is one. Else encrypt the file to a temporary one, `POST` that as `application/octet-stream` without a file name, delete it, and open the compose buffer with `:filename`, `:mimetype` and `:size` of the *original* file, `:url` and `:encryption`.

- After the encryption and after the upload the room must still be the joined one, else `You are not in this room`. No other guard is needed: a ciphertext may wait for a token and be sent again.
- `:encryption` is made by `neoment-events--media-source` from the helper's object and the answered `content_uri`. When it gives nil, the upload fails, so a file nobody could open is never announced.
- The request is a function of its own, `neoment-media--upload-encrypted`. An option of `neoment-media-upload` could be forgotten, and then name and type would leak.

`u` and `U` check `neoment-encrypt-refusal` first, so without a ready helper no file is asked for and the clipboard is not read.

### 4. Temporary files

The ciphertext gets a name from `make-temp-name` in `temporary-file-directory`; the helper refuses an existing file, so the race this function has does no harm. The helper's umask makes it 0600. The clipboard PNG is made by `make-temp-file`, as now.

Both are in one list, `neoment-media--temporary-files`, from before they are written. They are deleted when the upload answered, failed, was refused, or could not start, `C-g` and Lisp errors included. When the session ends, no callback runs, so what is in the list is deleted then: on `neoment-http-shutdown-hook` and `neoment-client-reset-hook` at depth 50, after the helper exited, and on `kill-emacs-hook`. At that last one the helper still runs and could create the ciphertext afterwards, so it is stopped first when the list is not empty. The user's own file is never in the list.

### 5. The content

An attachment plist with `:encryption` gives `file` instead of `url`, and a thumbnail with one gives `info.thumbnail_file` instead of `thumbnail_url`. The object is built by one function, taken out of `neoment-crypto-decrypt-file`. Never both keys. `info` does not change, so `size` and `mimetype` are of the original file.

`neoment-room--compose-attachment` (used by `e` and `w`) keeps `:encryption` instead of giving nil. It keeps a thumbnail only when it is encrypted like its file: a key would be readable next to a plain file, and an unencrypted preview would be announced as part of an encrypted one.

### 6. Two rules in the pipeline

`neoment-encrypt-attachment-p` is replaced by two questions about the content of an `m.room.message`, itself and its `m.new_content`:

- **It has a `url`:** refused in an encrypted room, with `This room is encrypted, but the file of this message is not` (`neoment-encrypted-room-message`). So no message looks private while its file is readable on the server, and a caller that took the wrong upload is noticed.
- **It has a `file`, or an `info.thumbnail_file`:** never sent in plaintext. `neoment-encrypt-send-event` then takes the encrypted path without asking for the plaintext one. In a room that is not encrypted, that ends when its encryption settings are fetched. This matters for a retry after the user left and joined the room again, when its encryption is unknown, since the key next to the URL would open the file for the server.

The commands follow: `neoment-encrypt-refusal` gets non-nil only for a plain file, asked on the compose attachment (`e`, `w`, `C-c C-c`) or on the content of the echo (`y`).

*Alternative for the first rule:* allow `url` for forwards and edits, as Element does. The file is on the server anyway, but then the rule could not catch a wrong upload, and the user would not know that the forwarded file is readable. Uploading it again encrypted is a feature of its own.

### 7. Edit and forward

- `neoment-encrypt-edit-refusal` also covers a message whose attachment is encrypted, sent in the clear or not: it can be edited only in a room known to be encrypted. The separate text for encrypted attachments goes away.
- `w` on an encrypted attachment asks for a room, and shows `This file is encrypted and can only be forwarded to an encrypted room` when the chosen one is not known to be encrypted. The message in the other room has the same key and URL, as in Element: its members may read this file and nothing else.

## Risks / Trade-offs

- [Everybody has to install the helper again] → The existing hint says how. The release must follow the merge at once.
- [Rust is checked in GitHub Actions only, as there is no cargo on the development machine] → As for the earlier steps; `Cargo.lock` changes only in the crate version.
- [An encrypted file is uploaded and never sent] → As in unencrypted rooms; without the key it is noise.
- [A plain copy stays on the server when the room was encrypted during the upload] → The room was unencrypted when it started, and Matrix has no way to delete media. It is not announced.
- [Emacs is killed or crashes during an upload] → The temporary file stays until the system cleans its directory; it is 0600.
- [A file name that is not valid UTF-8, or another `file-name-coding-system`] → The helper does not find the file, an error is shown and nothing is uploaded.
- [A server that needs `filename`] → It is optional in the specification, and Element leaves it out for encrypted files too.

## Migration Plan

Merge, tag `crypto-v0.6.0`, and run `M-x neoment-crypto-install`. Key stores, stored media and `cache.json` keep their formats. To go back, install 0.5.0 with the older Neoment.
