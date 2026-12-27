# Tasks

Rust is verified in GitHub Actions only (`crypto.yml`): the development machine has no cargo. Install no toolchain on it. "ERT" means tests run with `make test`; `make compile` and `make lint` must pass after each group.

## 1. Helper

- [x] 1.1 Raise the protocol version to 3 in `crypto/src/protocol.rs` and `neoment-crypto.el` and the crate to 0.3.0, add `matrix-sdk-common` `=0.21.0` as a direct dependency (`Cargo.lock` by hand), and update the fake helper, `crypto/tests/process.rs`, tests and README texts that name the version. Verify: ERT version tests pass, and `cargo build --locked` passes in GitHub Actions.
- [x] 1.2 Implement `decrypt` as in design decision 1. Verify with Rust tests in GitHub Actions, using a second `OlmMachine` that shares its session: the type and content come back as text without `state_key`, `sender` and other extra keys; `missing_key`; `withheld_unverified` and `withheld` after withheld events in a sync; `unknown_index`; `mismatched_sender` once the sender's device is known; an event encrypted for another room, an unknown algorithm and a list as `ciphertext` give `undecryptable`; a key given after a failure makes the same request succeed; `not_initialized`; no error text holds a value of the event.

## 2. Requests in Emacs

- [x] 2.1 Add `neoment-crypto-status`, `neoment-crypto-status-functions`, `neoment-crypto-room-keys-functions` and `neoment-crypto-decrypt` to `neoment-crypto.el` (design decision 2). Verify with ERT and the fake helper: the status and one run of the functions for each of not installed, start, question open, ready, crash, given up, stop; the keys of an answer are passed on; a timeout and `store_error` end in a restart; with `NEOMENT_TEST_CRYPTO_HELPER`, an event of an unknown session gives `missing_key`.
- [x] 2.2 Create `neoment-decrypt.el` with the request list (design decisions 2 and 5): order, at most 20 at the helper, none while a sync response waits, only string fields sent, `lost` on every way the helper can go, the event that was oldest in two crashes, cleared on client reset and shutdown before `neoment-crypto-stop` runs. Verify with ERT for each of these, including 50 events of 4 kB through the real pipe of the fake helper.
- [x] 2.3 Add `neoment-decrypt-events` for events outside a timeline, with bundled encrypted edits. Verify with ERT: the callback runs exactly once when all, some or no events can be decrypted, when the helper is off, when it dies, and with an edit bundled.

## 3. Applying decrypted events

- [x] 3.1 Add the slot `encrypted` to `neoment-message`, the decrypted event with its hidden wrapper, and the check "from an encrypted event"; refuse plaintext edits at the four places of design decision 4. Verify with ERT: each place refuses a plaintext edit and takes a decrypted one, also after the applied edit is redacted; JSON keys such as `encrypted` and `:encrypted` in a plaintext event do not make it look decrypted.
- [x] 3.2 Split the dispatch off `neoment-events-handle` and add the function that applies a decrypted event with the table of design decision 3, filling placeholders in place. Verify with ERT: each accepted type with each relation; state event, redaction, nested encrypted event, call, message without body and wrong relation change nothing; a relation inside the ciphertext is ignored; id, sender, time, reactions, quote, thread count, activity and unread state stay; the message object stays the same.
- [x] 3.3 Handle relations whose target is a placeholder: edits remembered and applied, votes pending. Verify with ERT all rows of the table in design decision 4, in tracked and untracked rooms, and in a detached window.
- [x] 3.4 Add the slot `undecrypted` and the jobs: made after an event was applied, removed on redaction, tracking changes and in unopened rooms, checked when a result comes. Clear the wrapper's content on redaction. Verify with ERT: redaction of a message, edit and reaction before, during and after decryption, live, pending and already redacted; room closed, closed and opened again, left, window dropped and shown again, logout and login during decryption; an unopened room with 100 encrypted messages keeps one job.
- [x] 3.5 Try again on new keys and when the helper gets ready. Verify with ERT: key after the message, before it, in the same sync response, and answered right after the failure; key of another session or room; only the room concerned is marked as changed; crash with a lost key answer; quit and start; helper installed later; events with a final reason are not sent again.
- [x] 3.6 Set the texts of design decisions 1 and 6 and re-render when they change. Verify with ERT each text for its state, and that no message still says `Decrypting…` after 30 seconds without an answer, a crash, or encryption turned off.

## 4. Everything that loads events

- [x] 4.1 Verify with ERT that sync, history, missing messages, context, thread pages, thread roots and room previews decrypt, with the timeline order, gaps, tokens, window ids and `neoment-room--note-page` results equal to those of the same events in plaintext.
- [x] 4.2 Use `neoment-decrypt-events` for quotes, pinned events and the thread list, and drop an undecrypted quote of a closed room's kept message so that it is fetched again. Verify with ERT: decrypted text, placeholder without a key, an edited root, a quote answered after logout, and a thread opened from a decrypted list entry.
- [x] 4.3 Let encrypted events through `neoment-room--poll-relation-event-p`. Verify with ERT: encrypted votes of a relations page are counted, an encrypted message there adds nothing, and the window rule still holds.

## 5. Where decrypted text goes

- [x] 5.1 Save messages with `encrypted` set as placeholders (design decision 7). Verify with ERT: the cache text holds no decrypted text for a message, attachment, mention, poll, edit, decrypted reaction on a plaintext message, or decrypted edit of one; a redacted one stays redacted; older caches load.
- [x] 5.2 Report skipped events of encrypted rooms and decrypted events by the kind of error. Verify with ERT, looking at `*Messages*`, the notifier and the desktop handler: an error with `SECRET` in a decrypted event applied directly, released from pending in a history page, and in a sync.
- [x] 5.3 Notifications of design decision 8 in `neoment-notify.el` and the job. Verify with ERT: decrypted body; fallback for failure, crash, closed room and helper not ready; exactly one notification in each, also with a second sync meanwhile; none for redaction, logout, quit, focus gained, history, late keys, and encrypted relations in a complete timeline.
- [x] 5.4 Treat links of encrypted messages as in an encrypted room, automatically and with `b`. Verify with ERT in a room known to be unencrypted, with the option nil and t.
- [x] 5.5 Refuse `e` by the `encrypted` slot and show decrypted events with `V`. Verify with ERT: `e`, `w` and `!` on decrypted messages, and the text of the `V` buffer for a decrypted, undecrypted and redacted message.

## 6. Documentation and checks

- [x] 6.1 Update the README: what is readable now, the texts of undecrypted messages and what to do about them, `cache.json`, previews after a restart, text in system notifications, mentions, attachments still encrypted, calls, and the "Not supported" section. Update the commentary of the changed files. Verify by reading each README hit of `grep -n -i 'encrypt' README.md` against the specs.
- [x] 6.2 Add `neoment-decrypt.el` and its test to the paths of `crypto.yml`. Verify that the workflow runs on the pull request and passes.
- [x] 6.3 Update the Purpose of `openspec/specs/matrix-encryption/spec.md`, which says that Neoment cannot decrypt. Verify with `openspec validate matrix-encryption --type spec --strict`.

## Workflow follow-up

- Manual check by the user before a release: read messages, edits, replies and thread replies sent from Element in an encrypted DM and room, with Neoment opened before and after they were sent.
