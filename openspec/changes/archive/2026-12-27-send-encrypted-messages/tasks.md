# Tasks

Rust is verified in GitHub Actions only (`crypto.yml`): the development machine has no cargo. Install no toolchain on it. "ERT" means tests run with `make test`; `make compile` and `make lint` must pass after each group.

## 1. Helper

- [x] 1.1 Raise the protocol to 5 in `crypto/src/protocol.rs` and `neoment-crypto.el` and the crate to 0.5.0 (`Cargo.lock` by hand). Update the fake helper, the tests and the README texts that name the version. Verify: the ERT version tests pass, and `cargo build --locked` passes in GitHub Actions.
- [x] 1.2 Implement `encrypt` as in design decision 3. Verify with Rust tests in GitHub Actions, using two dispatchers whose requests are answered by the test: upload, query, claim, to-device, then the content, and the second dispatcher decrypts it; the second message needs no request; unsent keys are asked for again, also after reopening the store; a device without one-time keys ends with a content; `rotation_period_msgs` 2; a removed user gives a new session; a reply keeps `m.relates_to` in the clear and nothing else of the content.
- [x] 1.3 Cover the errors of `encrypt`. Verify with Rust tests: content that is an array, a string or broken JSON; an invalid room id; an invalid user id is skipped; an unsupported algorithm; missing and invalid rotation values; no open store; no error text holds a value of the request.

## 2. Plaintext check

- [x] 2.1 Add `synced-at` to the client and the 60 second rule to `neoment-api-check-can-send` (design decision 2), and make the test fixtures count as synced. Verify with ERT: restored cache, old sync, stopped sync, failed fetch, `encrypted` never forgotten, two quick sends share a fetch, uploads follow the same rule, and no fetch with a recent sync.

## 3. Room facts

- [x] 3.1 Move the snapshot function of `neoment-moderation.el` to `neoment-client.el` with the memberships as an argument. Verify: the existing moderation tests pass, and ERT tests cover joined members that left, joined live meanwhile, or left live meanwhile.
- [x] 3.2 Add the slots `members-complete` and `encryption-settings`, set and cleared as in design decision 5. Verify with ERT: live, state block and history events, a non-empty state key, a limited and a complete timeline, and that neither slot is in `cache.json`.

## 4. Sending

- [x] 4.1 Add the queue and `neoment-crypto-encrypt` to `neoment-crypto.el`, sharing the lane with the rounds (design decision 4). Verify with ERT and the fake helper: order of requests, no overlap with a round, waiting sync responses first, device check first and failing, kinds that are backing off, a failure of each kind of request, the limit of 8 answers, the next entry after a failure, and rounds going on afterwards.
- [x] 4.2 Add `neoment-api-send-encrypted` with its check of the room and the body. Verify with ERT: transaction id and path, room left or joined again during a token wait, resend after a refused token, and a body without a ciphertext.
- [x] 4.3 Create `neoment-encrypt.el` with `neoment-encrypt-send-event`, `neoment-encrypt-refusal`, the fetch of the room facts and the end of waiting messages. Verify with ERT: members fetched once for two messages, order kept, invited members by history visibility, each failed fetch, 404 for the settings, a leave while keys are sent, crash, timeout, stop and replacement of the helper at each step, logout, quit and leaving the room.
- [x] 4.4 Use it in `neoment-compose-send-echo`. Verify with ERT: message, reply and thread reply; unknown room that turns out encrypted; room encrypted during a token wait; sending again after each failure with the same transaction id; removal of the echo by the encrypted event; attachment refused.
- [x] 4.5 Add a test that runs every failure of 4.1 to 4.4 with the text `SECRET` and checks that no request body and no line of `*Messages*` holds it, one test per other send path (edit, sticker, reaction, vote, poll end, attachment) with a ready helper, and one that finds no `/send/` path built outside the two functions of `neoment-http.el`. Verify: all pass, and the first fails when a plaintext fallback is put in by hand.

## 5. Commands

- [x] 5.1 Let `RET`, `r`, `t`, `y`, `C-c C-c` and forwarding work in encrypted rooms and change the refusal texts (design decision 6). Verify with ERT each command with the helper ready, not installed, starting and off, with an edit and an attachment, and without permission to post.
- [x] 5.2 Update the README: the sections on encrypted rooms and how the helper works, what is still refused, the new reasons for a message that was not sent, keys for unverified devices, "Not supported", and the commentary of the changed files. Verify by reading each hit of `grep -n -i 'encrypt' README.md` against the specs.
- [x] 5.3 Update the Purpose of `openspec/specs/matrix-encryption/spec.md`, which says that Neoment cannot encrypt. Verify with `openspec validate matrix-encryption --type spec --strict`.

## 6. Integration

- [x] 6.1 Add `neoment-encrypt.el` and its test to the paths of `crypto.yml`, and an ERT test with the real helper: two sessions, the test answering their requests, a message sent by one and shown by the other. Verify that the workflow runs on the pull request and passes.

## 7. Review

- [x] 7.1 Fetch the room facts again without a recent sync response, and for messages in the lane after skipped events (design decision 5). Verify with ERT: old, missing and future sync times, one shared fetch, a failed fetch, live events during it, order, the limit of one refetch, and sleep while a message waits.
- [x] 7.2 Apply the 60 second rule again in `neoment-api-send-guard` (design decision 2). Verify with ERT for messages and uploads, for a refresh before the request and after a refused token.
- [x] 7.3 Keep the lane going after `C-g` (design decision 4), and give `/members` a timeout of 60 seconds. Verify with ERT.

## Workflow follow-up

- Tag `crypto-v0.5.0` right after the merge, as the README describes.
- Manual check by the user: a message, a reply and a thread reply from Neoment are readable in Element, in a DM and in a room, also after a member left.
