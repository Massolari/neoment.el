# Design

## Context

See proposal.md for the motivation. The archived design `2026-12-27-send-encrypted-messages` describes the pipeline. Facts read in the code:

- `neoment-encrypt-send-event` takes the arguments of `neoment-api-send-event` and already accepts any event type. Only its refusal limits it to new text messages.
- The helper's `encrypt` command takes any event type. The library copies `m.relates_to`, whatever its `rel_type`, to the clear part of the event, and nothing else (checked in the source of matrix-sdk-crypto).
- The receiving side is done: `neoment-events` applies decrypted edits, reactions, votes and poll ends, and matches the user's own by event id and `unsigned.transaction_id`.
- `neoment-room-edit` refuses every message whose `encrypted` slot is `t`, since its edit could only be sent in plaintext.

### Audit of the callers

Everything that sends a room event, found by searching for `neoment-api-send-event`, `neoment-encrypt-send-event`, `neoment-compose-send*`, `neoment-api-request` and `send`:

| Sender | Event | Path today | After this change |
| --- | --- | --- | --- |
| `neoment-compose-send`, new message: `RET`, `r`, `t`, forward (`w`) | `m.room.message` | `neoment-compose-send-echo`, encrypted | unchanged |
| `neoment-room-send-again` (`y`), the only resend of a failed echo | `m.room.message` | `neoment-compose-send-echo`, encrypted | unchanged |
| The same two with an attachment (`u`, `U`, `w`) | `m.room.message` | refused | refused, until #364 |
| `neoment-compose-send` with `:replace` (`e`, and `C-c C-c` again after a failure) | `m.room.message` | plaintext function | encrypted |
| `neoment-compose-send-sticker` (`S`, also with `C-u` and in threads) | `m.sticker` | plaintext function | encrypted |
| `neoment-room-react` (`a`, `A`, `RET` or a click on a bubble) | `m.reaction` | plaintext function | encrypted |
| `neoment-room--send-poll-response` (`RET`, `Q`, click) | `m.poll.response` | plaintext function | encrypted |
| `neoment-room-poll-end` | `m.poll.end` | plaintext function | encrypted |

Looked at, and not concerned:

- **Location:** Neoment never sends one. `e` refuses it, and forwarding sends its text or is refused as an attachment.
- **Poll start:** no command creates one, and `w` and `e` refuse polls.
- **Threads:** a relation of the senders above. The thread list and pages only read.
- **Redactions** (`d`, removing a reaction): `neoment-api-redact`, always in the clear.
- **Spaces, moderation, pins, room settings, room upgrade:** state events through `neoment-api-send-state`, or membership endpoints, never encrypted.
- **Receipts, read markers, typing, reports, account data, `/sendToDevice`:** their own endpoints.
- **Uploads:** `neoment-api-send-guard` keeps refusing them. Room avatars are exempt, as now.
- **Calls:** `Z` opens a browser and sends nothing.

A `/send/` path is built only in the two functions of `neoment-http.el`, which a test already checks.

## Goals / Non-Goals

**Goals:**
- One rule for what is refused: attachments. Everything else is encrypted.
- After this change only `neoment-encrypt.el` calls the function that sends plaintext.

**Non-Goals:**
- A local echo or a progress sign for reactions, stickers and edits. They have none in unencrypted rooms either.
- Permission checks against the level of `m.room.encrypted` (see Risks).

## Decisions

### 1. Call the pipeline instead of the plaintext function

The five senders above call `neoment-encrypt-send-event` instead of `neoment-api-send-event`. The arguments and the results are the same, so their error texts, the rollback of a vote, the read marker and the compose buffer of an edit work without other changes. In a room that is not encrypted the pipeline calls the plaintext function, as before. A room that turns out to be encrypted during the check or a token wait gets the event encrypted instead of refused.

An edit keeps its transaction id for a second attempt with the same content. It is then encrypted anew under the same id, as an echo is.

*Alternative:* encrypt inside `neoment-api-send-event`. #362 did not do that because it would have sent untested kinds and attachments. Now it would move code between files without a gain.

### 2. Refuse attachments instead of allowing text

`neoment-encrypt-text-p` becomes `neoment-encrypt-attachment-p TYPE CONTENT`: non-nil for an `m.room.message` that has a `url` or `file`, itself or in its `m.new_content`. The pipeline refuses only that. No event can reach plaintext through this rule, since what follows it only encrypts. It keeps a file from being announced encrypted while it lies unencrypted on the server.

A sticker has a `url` too, but it is an image of a pack that is already public on the server, and other clients send it like that in encrypted rooms. So the rule looks at messages only.

Editing the caption of an unencrypted file sends its `url` again, so it is refused until #364 decides about files.

`neoment-encrypted-room-message` gets the new text. It stays the value by which the pipeline notices that a room turned out to be encrypted.

### 3. Commands ask before the user writes

`neoment-encrypt-refusal ROOM UNSUPPORTED` stays. The commands use it like this:

- The third argument of `neoment-room--ensure-can-post` is turned around: it says that an attachment is sent. `u` and `U` pass it, `e` and `y` pass it when their message has one, and the others drop their argument.
- `neoment-room-react`, `neoment-room--ensure-can-react`, `neoment-room-poll-vote` and `neoment-room--poll-end-refusal` use `neoment-encrypt-refusal` where they test `neoment-room-encrypted-p` now. The menu entry "End poll" follows by itself. An own reaction can still be removed without a helper.
- `neoment-compose-send-and-close` passes only the attachment, no longer the edit.

### 4. Editing an encrypted message

`neoment-room-edit` refuses with `Encrypted messages cannot be edited`:

- a placeholder, whose text is not known;
- a message with a non-nil `encrypted` slot when its room is not known to be encrypted. Its text came from a ciphertext, and the pipeline would send the edit in plaintext when the server says that the room is not encrypted. Such a room should not exist, so a refusal costs nothing.

`C-c C-c` repeats these checks, through the shared `neoment-encrypt-edit-refusal`. A room never stops being encrypted, but when the user leaves and joins it again while the compose buffer is open, the new room struct has unknown encryption, and a 404 from the server would let the edit out in plaintext. The compose buffer holds the message itself, so the check does not depend on the new struct having it. The buffer stays open and editable with its text.

The other refusals follow in their current order. The one for encrypted attachments now also covers messages that were sent encrypted.

### 5. Reactions are encrypted, as the issue asks

Element and the Matrix SDKs send `m.reaction` unencrypted in encrypted rooms on purpose: the relation, with the emoji, is in the clear anyway. The issue asks for encryption, and "nothing in plaintext in an encrypted room" is a rule that is simple to keep and to test. So reactions are encrypted. What this hides is only the event type and the shortcode of a custom emoji; the README says that the emoji is visible.

*Alternative:* send reactions in plaintext like the others. It would need an exception in the guard of `neoment-api-send-event`. If interoperability turns out to be bad, that exception is the only change needed.

## Risks / Trade-offs

- [Another client does not show an encrypted reaction, or notifies about it like about a message, since the server only sees `m.room.encrypted`] → The manual check with Element covers the first. The second is accepted; see decision 5 for the way back.
- [The server applies the power level of `m.room.encrypted`, while Neoment checks that of `m.reaction`, `m.sticker` or the poll event] → As for messages since #362. The server refuses, the error is shown and a vote is undone. Not changed here.
- [A reaction as the first event in a large room takes a while, with no sign of it] → The room key is needed for the next message anyway. A failure is shown.
- [A new sender calls the plaintext function] → It is refused in an encrypted room, and a test checks that only `neoment-encrypt.el` calls it.
