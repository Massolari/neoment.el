# Proposal

## Why

Neoment cannot read encrypted rooms (#320). Decryption needs a component that holds the keys, and Emacs has no safe crypto primitives. This change (issue #357, step 1a of #353) adds that component, a small Rust helper with an encrypted key store, and the elisp side that runs it. Later steps then only add commands.

## What Changes

- A Rust program `neoment-crypto` in `crypto/`, wrapping matrix-sdk-crypto. It speaks JSON lines on stdin and stdout, owns all keys, and never uses the network.
- A new module `neoment-crypto.el` that starts the helper with the sync of a logged-in session, checks its protocol version, sends requests with callbacks and timeouts, and restarts it after a crash, a limited number of times.
- An encrypted key store per user and device under `neoment/crypto/`. Its passphrase is read from `auth-source`, or generated and saved there on first use.
- The store is deleted on logout, on account deactivation, and when the server says the session is gone (for example, removed from another client). With a refresh token, a refresh is now tried first whenever the server refuses the access token, since it may only have expired. It is kept on quit, token refresh and soft logout.
- The device id the server returns at login is used. Until now a password or SSO login ignored it.
- A new option, `neoment-crypto-program`. When the program is not found nothing starts, and placeholders say `Unable to decrypt: encryption support is not installed`.
- A CI workflow that checks the Rust code, and the elisp module against the real helper. It runs only when `crypto/**`, `neoment-crypto.el`, its test file or the workflow itself changes.

Encrypted messages are still not decrypted, and nothing is uploaded.

Out of scope: sync integration and device key upload (#358), decryption (#359), attachments (#360), release binaries and an install command (#361).

## Capabilities

### New Capabilities

None. `matrix-encryption` already exists and owns these requirements.

### Modified Capabilities

- `matrix-encryption`: placeholder text without a helper; helper start, handshake, requests, crashes, key store, passphrase and privacy.
- `session-management`: a refresh before a session counts as expired; tokens of another device are not adopted; when the key store is deleted or kept; the helper on quit; the text of a cached placeholder.
- `device-management`: effect on the keys when this session is removed elsewhere.
- `matrix-auth`: the device id returned by the server is used.
- `client-configuration`: the option `neoment-crypto-program`.
- `continuous-integration`: checks of the Rust code and of the elisp module against the real helper.
- `room-timeline`: the placeholder face scenario no longer names one fixed text.

## Impact

- New: `crypto/` (`Cargo.toml`, `Cargo.lock`, `src/`), `neoment-crypto.el`, `test/neoment-crypto-test.el`, `test/fake-crypto-helper.sh`, `.github/workflows/crypto.yml`.
- Changed: `neoment-config.el`, `neoment-client.el`, `neoment-events.el`, `neoment-storage.el`, `neoment-auth.el`, `neoment-oauth.el`, `neoment-token.el`, `neoment-sync.el`, `neoment.el`, `README.md`, `.gitignore`.
- Rust dependencies: `matrix-sdk-crypto` and `matrix-sdk-sqlite` 0.21.0, pinned exactly. They need Rust 1.96 or later to build.
- No new Emacs package. `auth-source` is part of Emacs. The helper stays optional.
- Users with the helper installed may get one question about saving the passphrase after their first login.
