# Tasks

"ERT" means tests run with `make test`. `make compile` and `make lint` must pass after each group. No Rust changes.

## 1. Pipeline

- [x] 1.1 Replace `neoment-encrypt-text-p` by `neoment-encrypt-attachment-p` (design decision 2), use it in `neoment-encrypt--start`, change `neoment-encrypted-room-message`, and update the docstrings and commentary that say "only text messages". Verify with ERT: text, reply, edit, emote, sticker, reaction, vote and poll end are not attachments; a message and an edit with `url` or `file` are, and are refused with nothing sent.
- [x] 1.2 Call `neoment-encrypt-send-event` for edits and stickers in `neoment-compose.el`, and for reactions, votes and poll ends in `neoment-room.el` (design decision 1). Turn the "refused with a ready helper" tests of `neoment-encrypt-test.el` into one test per kind that checks: one `/send/m.room.encrypted/` request, event type and content given to the helper, `m.relates_to` in both, and no `SECRET` in any request or message. The clear part is made by the real helper and checked in 3.1.
- [x] 1.3 Cover the failures of each of the five kinds. Verify with ERT: a helper error, a crash and a failed key request send no plaintext and show the command's error; the vote is undone; the poll stays open; the compose buffer of the edit is editable with its text, and `C-c C-c` again uses the same transaction id; a room of unknown encryption that turns out encrypted, and one encrypted during a token wait, get the event encrypted; an unencrypted room gets the same request as before.
- [x] 1.4 Extend the test `neoment-encrypt-two-send-functions`: only `neoment-encrypt.el` calls `neoment-api-send-event`. Verify that it fails when a caller is added by hand.

## 2. Commands

- [x] 2.1 Turn around the argument of `neoment-room--ensure-can-post` and update its callers, `neoment-compose-send-and-close`, reactions and polls (design decision 3). Verify with ERT for `e`, `S`, `a`, `A`, `RET` on a bubble, `RET` and `Q` on a poll, "End poll" and `C-c C-c` on an edit, each with the helper ready, missing, starting and off, and without permission; removing an own reaction works in all of them; `u`, `U`, and `e`, `y`, `w` and `C-c C-c` with an attachment stay refused; a redaction goes to `/redact/` and never to the helper.
- [x] 2.2 Change the refusals of `neoment-room-edit` (design decision 4). Verify with ERT: own decrypted message, own decrypted message with an edit, placeholder, encrypted attachment, decrypted poll and sticker, someone else's message, and a decrypted message in a room of unknown encryption; `C-c C-c` on an edit of a decrypted message after the room was left and joined again sends nothing, also with a 404 answer, and keeps the buffer.
- [x] 2.3 Update the README: polls, "Encrypted rooms" (what is sent encrypted, what stays readable, including the emoji of a reaction and the target of an edit or vote, what is refused, editing), and "Not supported". Update the Purpose of `openspec/specs/matrix-encryption/spec.md`. Verify by reading each hit of `grep -n -i encrypt README.md` against the specs, that `grep -rn "only send text"` finds nothing in `*.el` and `README.md`, and with `openspec validate matrix-encryption --type spec --strict`.

## 3. Integration

- [x] 3.1 Extend the ERT test `neoment-crypto-real-helper-encrypts`: one session sends a reaction, an edit, a sticker, a vote and a poll end, the test checks that the clear part has `m.relates_to` where there is one and nothing else of the content, and the other session shows them. Verify that the `crypto.yml` workflow passes on the pull request; without a built helper the test is skipped locally.

## Workflow follow-up

- Manual check by the user: a reaction, an edit, a sticker, a vote and a poll end from Neoment appear in Element, and a removed reaction disappears there.
