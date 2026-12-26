# Proposal

## Why

The encryption helper (#357) creates keys that nobody knows about, so no other client can share a room key with Neoment. This change (issue #358, step 1b of #353) connects the helper to sync and to the server: the device uploads its keys, learns other users' devices and receives room keys. Decryption (#359) needs all three.

## What Changes

- The helper gets four commands: `receive_sync_changes`, `outgoing_requests`, `mark_request_as_sent` and `update_tracked_users`. The protocol version becomes 2, so an older helper is refused with the existing message and has to be built again.
- Each sync response's to-device events, device list changes and key counts are given to the helper before its rooms are processed.
- The next sync request waits for the helper to store them, for at most 10 seconds per outage. Sync never waits when no helper is used.
- A session that replaces another one while a sync request is in flight, or waits for the helper, now starts its own sync. Before, the old request could block it for good.
- The saved sync token is never newer than the last response the helper stored, so room keys survive a crash of Emacs or of the helper.
- Neoment sends the requests the helper asks for (key upload, key query, key claim, to-device messages, signature upload), one round at a time, with a delay before a failed kind of request is tried again.
- The members Neoment knows in encrypted rooms are given to the helper, so it follows their devices.
- Before the first key upload, Neoment checks that the session has the device id it believes it has, and that the server holds no other keys for it. Otherwise it corrects the id, or turns encryption off and says to log in again.
- **BREAKING**: a new login gets a new random device id instead of the fixed `emacs-matrix-client`, since a device id must not get a second set of keys. Password and SSO logins are named `Neoment (Emacs)` in session lists. Sessions that are already logged in keep their id.
- Error messages of key requests show the HTTP status and error code only, because servers can repeat keys in the error text. A response that is not valid JSON is reported without quoting it.

Encrypted messages are still shown as placeholders.

Out of scope: decryption and the retry of waiting events (#359), sending encrypted messages, complete member lists of encrypted rooms (phase 2), verification (phase 3).

## Capabilities

### New Capabilities

None. `matrix-encryption` owns the exchange with the helper.

### Modified Capabilities

- `matrix-encryption`: crypto sections of sync, outgoing requests and their retries, tracked users, check before the first upload, helpers that stop answering, protocol version 2, secrets in request errors.
- `matrix-sync`: the crypto step in the processing order, the wait before the next request, and the end of the old loop when the session is replaced.
- `session-management`: which sync token is saved, when the periodic save happens, and the default device id.
- `matrix-auth`: a new device id per login, and the name of new sessions.

## Impact

- Rust: `crypto/src/protocol.rs`, `crypto/Cargo.toml` and `Cargo.lock` (version 0.2.0; `http` becomes a direct dependency, `ruma` gets the feature `client-api-c`; both are in the lock file already), `crypto/tests/process.rs`.
- Elisp: `neoment-crypto.el`, `neoment-sync.el`, `neoment-http.el`, `neoment-client.el`, `neoment-storage.el`, `neoment-auth.el`, `neoment-room.el`, `README.md`.
- Tests: `test/neoment-crypto-test.el`, `test/neoment-sync-test.el`, `test/neoment-auth-test.el`, `test/fake-crypto-helper.sh`, and tests that expect the fixed device id.
- Server: new requests to `/keys/upload`, `/keys/query`, `/keys/claim`, `/sendToDevice`, `/keys/signatures/upload` and, once per new key store, `/account/whoami`. They are only made when the helper is installed and ready.
