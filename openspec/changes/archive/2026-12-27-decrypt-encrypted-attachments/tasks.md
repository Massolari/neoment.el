# Tasks

Rust is verified in GitHub Actions only (`crypto.yml`): the development machine has no cargo. Install no toolchain on it. "ERT" means tests run with `make test`; `make compile` and `make lint` must pass after each group.

## 1. Helper

- [x] 1.1 Raise the protocol version to 4 in `crypto/src/protocol.rs` and `neoment-crypto.el` and the crate to 0.4.0 (`Cargo.lock` by hand), and update the fake helper, the Rust and ERT tests and the README texts that name the versions. Verify: ERT version tests pass, `grep -rn 'protocol 2\|needs 3' README.md test` finds nothing outdated, and `cargo build --locked` passes in GitHub Actions.
- [x] 1.2 Implement `decrypt_attachment` as in design decision 1 and describe it in the module comment. Verify with Rust tests in GitHub Actions: round trip with `AttachmentEncryptor` for 0 bytes, 1 byte and 1 MB; the example of the library (`It's a secret to everybody`); one byte changed, cut short, and another hash give `wrong_hash` and no target; missing `hashes`, other `v`, `alg` and key length give `bad_request`; a missing source and a target in a missing directory give `file_error`; an existing target is unchanged; the source is unchanged; no error holds the key; works before `init` but not before `hello`. In `crypto/tests/process.rs`: a failure and then a success in one run.

## 2. Attachments of events

- [x] 2.1 Add `neoment-events--media-source` and `:encryption` to attachments and thumbnails (design decision 2). Verify with ERT all scenarios of the `matrix-events` delta, for messages, stickers, live, pending and bundled edits, reverted edits and quotes; each value with and without padding, too short, and of another type; and that a decrypted message with only `file` shows its bubble, its caption, the room list preview and the notification text of a plain one.
- [x] 2.2 Verify with ERT that `cache.json` holds neither the key nor the file name of the attachment of a decrypted message, and that the attachment of a plain event with `file` is equal after saving and loading.
- [x] 2.3 Refuse `w` and `e` and make `neoment-room--compose-attachment` drop what is encrypted (design decision 7). Update the docstrings that describe the attachment plist. Verify with ERT the scenarios of the `message-actions` delta, and that forwarding a decrypted text and a plain attachment works as before.

## 3. Requests in Emacs

- [x] 3.1 Add `neoment-crypto-decrypt-file` and `neoment-decrypt-file` (design decision 5), and teach the fake helper the command: success by a visible change of the bytes, each error code, dying and hanging, chosen by the content of the ciphertext. Verify with ERT: one file at the helper at a time, in order, with an event in between; no wait for sync responses; exactly one callback for success, each code, a crash at the first of three files, a timeout, `neoment-crypto-stop` and encryption given up; none after logout and quit; a crash at a file does not count against an event; with `NEOMENT_TEST_CRYPTO_HELPER`, the example of the library is decrypted by the real helper.

## 4. Download and commands

- [x] 4.1 Give `neoment-media-download` and `neoment-media--file-name` the encryption and add `neoment-media--download-attachment` for the four downloading places (design decisions 3 and 4). Verify with ERT and stubbed requests: `o`, `O`, `s` and `o` on the inline image get the decrypted file, audio reaches the player; mode 0600, also with the umask 022; no `.part` file is left after success, HTTP error, each error code, crash and timeout; one download and one decryption for two requests; a stored file is used without a helper; the names of plain files are unchanged; both "Same URL" scenarios; the partial files of an encrypted file have ASCII names, one pair per final name; each waiting callback runs although another fails or is quit, and gets an error when the rename fails.
- [x] 4.2 Return the texts for a helper that is not ready, without a request. Verify with ERT each text in the message `Error fetching attachment: ...`, for `o`, `O`, `s` and the image line, and that `s` writes no file.
- [x] 4.3 Run `neoment-media--forget-downloads` on client reset too, after `neoment-crypto-stop` in both hooks, for both partial files. Verify with ERT: logout during the download and during the decryption, then login and opening the same plain and encrypted attachment again; quit during both leaves no partial file; no callback, message or program start results from the old session.

## 5. Inline images

- [x] 5.1 Pass the encryption in `neoment-media-add-images`, remember failed decryptions, and render again when the helper gets ready (design decision 6). Verify with ERT: image shown, sized and zoomed from the header line, bubble line and image line; video and location thumbnails; an encrypted video without a thumbnail makes no request; no request path holds `/thumbnail/`; a wrong hash is downloaded once in ten renders without a message, and `o` tries again; an image that kills the helper causes one restart while others are shown; images left out while the helper starts appear when it is ready; a terminal frame makes no request; thread and preview buffers.

## 6. Documentation

- [x] 6.1 Update the README: "Encrypted rooms" (attachments open, texts when they do not, forwarding refused), the pantalaimon list, "Files" (decrypted files in `cache/media/`, their mode, that they stay after logout, redaction and quit, and that they can be deleted), and "Not supported" (sending encrypted attachments only). Update the commentary of `neoment-media.el`, `neoment-decrypt.el` and `neoment-crypto.el`, and the Purpose of the `matrix-encryption` and `media-attachments` specs. Verify by reading each README hit of `grep -n -i 'encrypt' README.md` against the specs, and with `openspec validate --all --strict`.
- [x] 6.2 Verify the whole change: `make compile lint test` passes, and `crypto.yml` and the CI workflow pass on the pull request.

## Workflow follow-up

- Manual check by the user before a release: an image, a video, an audio message and a PDF sent from Element in an encrypted room are shown and opened, played or saved from the keyboard, in the room, in a thread and after a restart of Emacs.
