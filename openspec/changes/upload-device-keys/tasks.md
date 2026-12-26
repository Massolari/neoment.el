# Tasks

Rust is verified in GitHub Actions only (`crypto.yml`). The development machine has no cargo and 675 MB of free disk space: install no toolchain and build nothing large on it.

## 1. Helper commands

- [ ] 1.1 Raise the protocol version to 2 in `crypto/src/protocol.rs` and `neoment-crypto.el`, and the crate to 0.2.0 (also in `Cargo.lock`); add `http` and the `ruma` feature `client-api-c`; update the fake helper and the tests that name the version. Edit the lock file by hand. Verify in GitHub Actions that `cargo build --locked` accepts it, and with `make test` that the ERT version tests pass.
- [ ] 1.2 Implement `receive_sync_changes` and `update_tracked_users` as in design decision 1, with `not_initialized`. Verify with Rust tests in GitHub Actions: an Olm-encrypted `m.room_key` made by a second `OlmMachine` reports its room and session; the same batch again gives no error and no key; one malformed event does not stop the others; empty and missing fallback lists; `bad_request` and `store_error` texts repeat no value; an invalid user id is skipped.
- [ ] 1.3 Implement `outgoing_requests` and `mark_request_as_sent` for the five kinds, with bodies and responses as strings, the claims of `get_missing_sessions` and the order of design decision 1. Verify with Rust tests in GitHub Actions: a new machine asks for an upload with device and one-time keys and a query of its own user with `[]`; after both are marked neither comes back; a tracked user is queried; each kind of body has its endpoint's shape; a response that is not JSON, or has the wrong shape, gives `bad_request` and the request is offered again; after reopening the store an unmarked upload has the same key ids.

## 2. Transport

- [x] 2.1 Add `:body` to `neoment-http-request` and check it with `:as 'string` in both backends; report invalid JSON as `Invalid JSON` only. Verify with ERT tests: the string arrives unchanged with non-ASCII text and `[]`, the content type is JSON, `:json` works as before, and the error text holds no part of the response.
- [x] 2.2 Add the wrapper for steps and the error text of design decision 10 to `neoment-crypto.el`. Verify with ERT tests: an error whose data holds `SECRET`, a 400 whose `error` and `errcode` hold `SECRET`, and a normal `M_UNKNOWN`, looking at `*Messages*` and at the notifier.

## 3. Sync

- [x] 3.1 Add the slot `crypto-batches` and the queue of design decision 2, called from `neoment-sync-process` and drained when the key store opens. Verify with ERT tests with the fake helper: sections sent before the rooms are processed, in order, one at a time; kept while a question is open; `bad_request` drops one; an error, a timeout and `die` lead to a restart and the same batch again; giving up drops all; no helper adds none; quit and start keep them; a processing error or a debugger quit still leaves them queued.
- [x] 3.2 Add `neoment-crypto-call-when-stored`, the wait in `neoment-sync--run`, the save after it, and the stop of sync on `neoment-client-reset-hook`. Verify with ERT tests with a stubbed clock: the request follows the answer; 10 s without one; no second wait before the queue was empty; at once when encryption goes off; start, stop and logout during the wait; a client reset while a request is in flight and another during the wait, each followed by a login whose first request is sent at once, once, with its own token, while the old answer or the end of the old wait changes nothing; a reset without a login sends nothing and leaves no timer; a logout, an expiry and a restore still leave the loop as in the table of design decision 3; no helper means no wait; every tenth sync saves once.
- [x] 3.3 Save the token of the oldest waiting batch. Verify with ERT tests: a token refresh during the wait saves the old token, null for the first sync, the new one after the answer and after giving up, and no event content in `cache.json`.
- [x] 3.4 Verify with an ERT test that the filter of the sync request has no part that could drop the crypto sections, and update the commentary of `neoment-sync.el` and `neoment-crypto.el`.

## 4. Key requests

- [x] 4.1 Implement the round of design decision 5 with its endpoints and guards. Verify with ERT tests: each kind goes to its endpoint with its body and is marked with its response; an encoded event type and transaction id; one round at a time; `again`; five rounds at most; logout, quit, crash and a token refresh during a round send nothing more and touch no other account.
- [x] 4.2 Implement the backoff per kind and its timer. Verify with ERT tests with a stubbed clock: 5, 10, 20, 40, 60, 60 s, 300 s for a 403 and for an unusable answer, `retry_after_ms`, reset after a success, other kinds go on, ten syncs cause no extra request, one message per kind, and no timer remains after a stop.
- [x] 4.3 Implement the check of design decision 8. Verify with ERT tests: no keys, the same keys and other keys on the server, a different and a missing id in `whoami`, a failed check, one check per state, and that a corrected id is saved, uses its own store and keeps the queue.
- [x] 4.4 Implement `neoment-crypto-track-rooms` and its four callers. Verify with ERT tests for each scenario of "Tracked users", and that a second call sends nothing.

## 5. Device ids

- [x] 5.1 Make new device ids as in design decision 7 and add the session name to the login. Verify with ERT tests: first login, login after logout, deactivation, removal, removal with keys used by another Emacs, soft logout, account switch, a restored session with the old id and one without an id, and the OAuth scope; adapt the tests that expect the fixed id.

## 6. Documentation

- [x] 6.1 Update the README: "Encryption helper" (what is sent to the server, rebuilding for protocol 2, the message about other keys and what to do, keys lost while encryption is off, one login per Emacs, `neoment-save-session` nil), "Encrypted rooms" (still nothing decrypted), "Files", "Troubleshooting" and the default device id where it is mentioned. Verify each claim against the code.

## 7. Integration checks

- [ ] 7.1 Extend the test with the real helper: open a store, send a sync batch, run a round against a fake server that answers uploads and queries, and check that the second start does not upload the device keys again. The test stays in `test/neoment-crypto-test.el`, so the path filter of `crypto.yml` needs no change. Verify in GitHub Actions that the test ran and was not skipped.
- [ ] 7.2 Run `make compile lint test` locally, with the test of the real helper skipped. Verify that all pass without warnings, and that every step of `crypto.yml` passes in GitHub Actions.
- [x] 7.3 Run `openspec validate --all --strict` and verify that it passes.

## Workflow follow-up

- Manual check by the user with a test account, since it needs a homeserver and a second client: after a login Element shows the session `Neoment (Emacs)` with its keys, and `/keys/query` lists it.
- When archiving, update the Purpose of `openspec/specs/matrix-encryption/spec.md`: the helper now takes part in sync and uploads keys.
- For #359: `room_keys` is empty when a batch is given a second time, so waiting events must also be tried again when the helper becomes ready.
