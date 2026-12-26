# matrix-encryption Specification

## Purpose

Defines how Neoment treats encrypted rooms while it cannot decrypt or encrypt: encrypted messages are shown as placeholders, and nothing is sent in plaintext to a room that is, or may be, encrypted.

## Requirements

### Requirement: Encrypted message placeholder
An `m.room.encrypted` event SHALL add a timeline message with the event's id, sender and timestamp and the text `Unable to decrypt: encryption is not supported yet`, whether it comes from sync, a history page, a missing messages page, the events around another event, a thread page or a room preview. An event received more than once SHALL add one message.

#### Scenario: Live event
- **WHEN** sync delivers the encrypted event `$e` from `@bob:s` in an open room
- **THEN** the timeline shows one message `$e` from `@bob:s` at the event's time with the placeholder text

#### Scenario: History event
- **WHEN** a history page holds an encrypted event
- **THEN** its placeholder is shown at its place in the timeline

#### Scenario: Seen twice
- **WHEN** the same encrypted event arrives from sync and then in a history page
- **THEN** it is shown once

### Requirement: Placeholder in threads and replies
The placeholder SHALL use the relation the encrypted event carries in the clear: a thread reply SHALL belong to its thread, and a reply SHALL show the quote of the message it replies to. The quote of an encrypted message SHALL show the placeholder text.

#### Scenario: Encrypted thread reply
- **WHEN** an encrypted event has `m.relates_to` `{rel_type:"m.thread", event_id:"$root"}`
- **THEN** its placeholder is shown in the thread buffer of `$root` and not in the room timeline

#### Scenario: Reply to an encrypted message
- **WHEN** a message replies to an encrypted event that is not loaded
- **THEN** its quote shows the sender of that event and the placeholder text

### Requirement: Related encrypted events add no placeholder
An encrypted event whose `rel_type` is `m.replace`, `m.annotation` or `m.reference` SHALL add no message and change no other message. An encrypted event with a `state_key` SHALL add nothing.

#### Scenario: Encrypted edit
- **WHEN** an encrypted event replaces the encrypted message `$e`
- **THEN** only the placeholder of `$e` is shown, unchanged and not marked as edited

#### Scenario: Encrypted poll vote
- **WHEN** an encrypted event has the `rel_type` `m.reference`
- **THEN** no message is added

### Requirement: Placeholders show no event content
Neoment SHALL NOT show any text, mention or attachment found in the content of an encrypted event, in the timeline, a quote, the room list or a notification.

#### Scenario: Stray plaintext body
- **WHEN** an `m.room.encrypted` event has a `body` `secret` next to its ciphertext
- **THEN** the placeholder text is shown and `secret` is shown only by the raw event view

### Requirement: Raw encrypted event kept
The raw event of a placeholder in an open room SHALL be kept, so that `V` shows its JSON.

#### Scenario: Show the raw event
- **WHEN** the user presses `V` on a placeholder
- **THEN** the event's JSON is shown with its `ciphertext`

### Requirement: No plaintext in encrypted rooms
Neoment SHALL NOT send a room event to a room that is encrypted. This covers messages, replies, thread messages, edits, attachments, stickers, reactions, poll votes, poll ends, forwarded messages and messages sent again. The refusal SHALL say `This room is encrypted; Neoment cannot send encrypted messages yet`.

#### Scenario: Each kind of event
- **WHEN** a message, edit, sticker, reaction, poll vote or poll end is sent to an encrypted room
- **THEN** no `/send/` request is made and the refusal is shown

#### Scenario: Unencrypted room
- **WHEN** a message is sent to a room known to be unencrypted
- **THEN** it is sent at once, with no encryption request

### Requirement: Unknown encryption is checked before sending
When a room's encryption is unknown, its `m.room.encryption` state SHALL be fetched before anything is sent. The event SHALL be sent only when the answer is `404 M_NOT_FOUND`. Sends waiting for the same room SHALL share one fetch and go out in the order they were made.

#### Scenario: Not encrypted
- **WHEN** the fetch answers `404 M_NOT_FOUND`
- **THEN** the waiting event is sent once and later sends to the room need no fetch

#### Scenario: Encrypted
- **WHEN** the fetch answers 200
- **THEN** nothing is sent and the refusal for encrypted rooms is shown

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and `two` before the fetch answers `404 M_NOT_FOUND`
- **THEN** one fetch was made, and `one` and `two` are sent once each, in that order

### Requirement: Checked again right before sending
When a room event or an attachment upload waits for a new access token, or is sent again after its token was refused, the room SHALL be checked again right before the request is made. If it became encrypted, or the user left it, the request SHALL NOT be made, and the refusal SHALL be reported once, as for any refused send.

#### Scenario: Encrypted during a token refresh
- **WHEN** a message waits for a token refresh, a sync makes its room encrypted, and the refresh then succeeds
- **THEN** no `/send/` request is made and the message is shown as not sent, with the refusal as the reason

#### Scenario: Encrypted before a resend
- **WHEN** the send of a message is refused with `401 M_UNKNOWN_TOKEN`, its room becomes encrypted, and the token is then refreshed
- **THEN** the message is not sent again

### Requirement: Failed encryption check refuses the send
When that fetch fails with any other answer, a network error, `C-g` while it starts, or no answer within 60 seconds, the event SHALL NOT be sent and the reason SHALL be `Could not check whether the room is encrypted`. The next send SHALL fetch again.

#### Scenario: Server error
- **WHEN** the fetch answers 500
- **THEN** nothing is sent, the reason is shown and the room's encryption stays unknown

#### Scenario: Interrupted
- **WHEN** the user presses `C-g` while the fetch starts
- **THEN** every message waiting for it is shown as not sent, and sending one again makes a new fetch

#### Scenario: Not found without the error code
- **WHEN** the fetch answers 404 without `M_NOT_FOUND`
- **THEN** nothing is sent

### Requirement: Waiting sends end with the room or session
A send waiting for the encryption check SHALL NOT be sent after the user left the room, logged out, changed account or quit.

#### Scenario: Logout during the check
- **WHEN** the user logs out while a message waits for the check and the answer then arrives
- **THEN** no message is sent and its text is in the `*neoment-unsent*` buffer

### Requirement: Requests that are never encrypted stay allowed
In an encrypted room, redactions, state events, membership changes, receipts, read markers, typing notices, reports and room avatar uploads SHALL be sent as in any other room, with no encryption check.

#### Scenario: Redact in an encrypted room
- **WHEN** the user redacts a placeholder they may redact
- **THEN** the redaction is sent

#### Scenario: Topic of an encrypted room
- **WHEN** the user changes the topic of an encrypted room
- **THEN** the state event is sent
