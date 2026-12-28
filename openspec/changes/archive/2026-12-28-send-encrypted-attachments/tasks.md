# Tasks

Rust is verified in GitHub Actions only (`crypto.yml`): the development machine has no cargo. Install no toolchain on it. "ERT" means tests run with `make test`; `make compile` and `make lint` must pass after each group.

## 1. Helper

- [x] 1.1 Raise the protocol to 6 in `crypto/src/protocol.rs` and `neoment-crypto.el` and the crate to 0.6.0 (`Cargo.lock` by hand). Update the fake helper, the tests and the README texts that name the version. Verify: the ERT version tests pass, `grep -rn "0\.5\.0\|protocol 5" README.md crypto test` finds nothing outdated, and `cargo build --locked` passes in GitHub Actions.
- [x] 1.2 Implement `encrypt_attachment` (design decision 1) and describe it in the header of `protocol.rs`. Verify with Rust tests in GitHub Actions: round trip through `decrypt_attachment` for 0 bytes, 1 byte and 1 MB; two encryptions of one file give different keys, IVs and ciphertexts; the source is unchanged; missing source, existing target and missing directory give `file_error` and leave no new file; malformed arguments give `bad_request` without repeating a value; no open key store is needed.

## 2. Client side of the helper

- [x] 2.1 Let the file queue of `neoment-decrypt.el` hold a function, and add `neoment-crypto-encrypt-file` and `neoment-encrypt-file` (design decision 2). Add the command to the fake helper. Verify with ERT: the existing file tests pass unchanged; one file at a time across both kinds; each file ends once after an error, crash, timeout, stop and replacement of the helper, and never after a logout; the text of a lost file.
- [x] 2.2 Extend the ERT test `neoment-crypto-real-helper-file`: encrypt a file, check mode 0600, turn the result into `:encryption` with `neoment-events--media-source`, and decrypt it. Verify that `crypto.yml` passes on the pull request.

## 3. Content and pipeline

- [x] 3.1 Take the `file` object out of `neoment-crypto-decrypt-file` into a function, and use it in `neoment-compose-message-content` and `neoment-compose--attachment-info` (design decision 5). Verify with ERT: `file` and no `url`, `thumbnail_file` and no `thumbnail_url`, blank caption, thread, edit with the file only in `m.new_content`, a round trip through `neoment-events--content-attachment`, and unchanged content for plain attachments.
- [x] 3.2 Replace `neoment-encrypt-attachment-p` by the two rules of design decision 6 and change `neoment-encrypted-room-message`. Verify with ERT: a message and an edit with `file` are sent encrypted, and no request, error or line of `*Messages*` holds the key, file name or caption; with `url` they are refused in an encrypted room; with `file` nothing goes to `/send/m.room.message/` in a room that is unencrypted, of unknown encryption with each answer, or left and joined again; a retry has the same transaction id and content and makes no upload; the echo of an encrypted image shows it.

## 4. Upload

- [x] 4.1 Add `neoment-media--upload-encrypted`, the list of temporary files with its hooks, and the new flow of `neoment-media--upload-and-compose` (design decisions 3 and 4). Let `u` and `U` start when the helper is ready. Verify with ERT for both keys, with a file holding `SECRET` and the name `SECRET.png`: the uploaded bytes are what the helper wrote, the type is `application/octet-stream`, and no request holds `SECRET`; the compose buffer has the original name, type and size; unknown encryption that turns out encrypted, unencrypted or unknown; room encrypted during a token wait and during a plain upload; an unencrypted room makes the same request as before.
- [x] 4.2 Cover the failures. Verify with ERT that nothing in plaintext is uploaded, one error is shown, no compose buffer opens and no temporary file is left after: a helper that is missing, starting or off; a helper error, crash, timeout and stop; an answer without a usable `file`; a refused upload, one without a `content_uri` and one that cannot start; the room left before and during the upload; `C-g`; logout, quit and `kill-emacs-hook` at each step. Also that the PNG is deleted after a successful plain upload, and that the user's own file is never deleted.
- [x] 4.3 Add a test like `neoment-encrypt-two-send-functions`: `/media/v3/upload` is only in `neoment-media-upload` and `neoment-media--upload-encrypted`, and `neoment-media-upload` is called only by the avatar functions and `neoment-media--upload-and-compose`. Verify that it fails when a caller is added by hand, and that avatars are uploaded in plaintext for an encrypted room without asking the helper.

## 5. Commands

- [x] 5.1 Change `neoment-room--compose-attachment`, `e`, `w`, `y` and `C-c C-c` (design decisions 5 to 7), and the docstrings that say that encrypted attachments are never sent. Verify with ERT for each: encrypted and plain attachment, an encrypted, plain and no thumbnail, a target room that is encrypted, unencrypted, unknown and left meanwhile, the helper ready and off, and a room without permission to post.
- [x] 5.2 Update the README: "Encrypted rooms" (uploading, what the server sees of a file, editing and forwarding, the refusals, the texts of a failed encryption), the version numbers of the helper, and "Not supported". Update the commentary of the changed files, and the Purpose of `openspec/specs/matrix-encryption/spec.md` and `openspec/specs/media-attachments/spec.md`. Verify by reading each hit of `grep -n -i 'encrypt\|upload' README.md` against the specs, that `grep -rn "cannot send attachments" *.el README.md test` finds nothing, and with `openspec validate --all --strict`.

## 6. Integration

- [x] 6.1 Run `make test`, `make compile`, `make lint` and `openspec validate --all --strict --no-interactive`. Verify that all pass and that `crypto.yml` runs and passes on the pull request.

## Workflow follow-up

- Tag `crypto-v0.6.0` right after the merge, as the README describes.
- Manual check by the user: an image and a PDF sent with `u`, and a screenshot sent with `U`, open in Element, in a room and in a thread; an edited caption and a forward to another encrypted room show there too.
