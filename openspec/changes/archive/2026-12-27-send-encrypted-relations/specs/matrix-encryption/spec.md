# Spec Delta

## ADDED Requirements

### Requirement: Encrypted reactions, edits, stickers and poll events
A reaction, edit, sticker, poll vote or poll end for an encrypted room SHALL be encrypted and sent like a text message, in the order of the messages, with its real event type and content inside the ciphertext. When that fails, for any reason, nothing SHALL be sent in plaintext and the error SHALL be shown as for a failed send in an unencrypted room.

#### Scenario: Reaction
- **WHEN** the user reacts 👍 to `$1` in an encrypted room with a ready helper
- **THEN** one request to `/send/m.room.encrypted/<transaction id>` is made and none to `/send/m.reaction/`

#### Scenario: Edit
- **WHEN** the user edits their message `$1` to `secret` in an encrypted room
- **THEN** an encrypted event is sent, no request holds `secret`, and `$1` shows `secret` once the event arrives through sync

#### Scenario: Sticker
- **WHEN** the user sends a sticker to an encrypted room
- **THEN** its event is sent encrypted and other members see the sticker

#### Scenario: Vote and end
- **WHEN** the user votes in a poll and then ends it in an encrypted room
- **THEN** an encrypted vote and then an encrypted poll end are sent

#### Scenario: Helper error
- **WHEN** the helper answers with an error, or crashes, while it encrypts a reaction, edit, sticker, vote or poll end
- **THEN** no `/send/` request is made and an error with the reason is shown

## MODIFIED Requirements

### Requirement: No plaintext in encrypted rooms
Neoment SHALL NOT send a room event in plaintext to a room that is encrypted. Text messages, replies, thread messages, forwarded text messages, these sent again, edits, stickers, reactions, poll votes and poll ends SHALL be encrypted. Attachments, and edits of a message with one, SHALL be refused with `This room is encrypted; Neoment cannot send attachments in it yet`.

#### Scenario: Each kind of event
- **WHEN** an edit, sticker, reaction, poll vote or poll end is sent to an encrypted room with a ready helper
- **THEN** the only `/send/` request is one to `/send/m.room.encrypted/`

#### Scenario: Attachment
- **WHEN** a message or an edit with an attachment is sent to an encrypted room
- **THEN** no `/send/` request is made and the refusal is shown, also when the helper is ready

#### Scenario: Unencrypted room
- **WHEN** a message is sent to a room known to be unencrypted, with a recent sync
- **THEN** it is sent at once, with no encryption request, and the helper is not asked for anything

### Requirement: Unknown encryption is checked before sending
When a room's encryption is unknown, its `m.room.encryption` state SHALL be fetched before anything is sent. The event SHALL be sent in plaintext only when the answer is `404 M_NOT_FOUND`. Sends waiting for the same room SHALL share one fetch and go out in the order they were made.

#### Scenario: Not encrypted
- **WHEN** the fetch answers `404 M_NOT_FOUND`
- **THEN** the waiting event is sent once and later sends to the room need no fetch while sync is recent

#### Scenario: Encrypted
- **WHEN** the fetch answers 200
- **THEN** a waiting event is encrypted, or fails with the reason why it cannot be, and one with an attachment is refused

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and `two` before the fetch answers `404 M_NOT_FOUND`
- **THEN** one fetch was made, and `one` and `two` are sent once each, in that order

### Requirement: Checked again right before sending
When a room event or an attachment upload waits for a new access token, or is sent again after its token was refused, the room SHALL be checked again right before the request is made. If the user left it, the request SHALL NOT be made. If it became encrypted, a request in plaintext SHALL NOT be made: the event SHALL then be encrypted, and an attachment refused. A refusal SHALL be reported once, as for any refused send.

#### Scenario: Encrypted during a token refresh
- **WHEN** a message waits for a token refresh, a sync makes its room encrypted, and the refresh then succeeds
- **THEN** no request with its text is made, and the message is sent encrypted when the helper is ready and shown as not sent, with the reason, when it is not

#### Scenario: Encrypted before a resend
- **WHEN** the send of a message is refused with `401 M_UNKNOWN_TOKEN`, its room becomes encrypted, and the token is then refreshed
- **THEN** the message is not sent in plaintext again

#### Scenario: Reaction
- **WHEN** a reaction waits for a token refresh and its room becomes encrypted
- **THEN** no request to `/send/m.reaction/` is made, and the reaction is sent encrypted when the helper is ready and fails with the reason when it is not

### Requirement: What stays readable of a sent message
The `m.relates_to` of an event SHALL be in the clear part of the encrypted event, as in an unencrypted room: that of a reply, thread message, edit, reaction, poll vote or poll end. The text, its formatting, its mentions, the new content of an edit, the choice of a vote and the image of a sticker SHALL NOT be there.

#### Scenario: Reply
- **WHEN** the user replies `yes @bob:s` to `$1` in an encrypted room
- **THEN** the clear part has `m.relates_to` with `m.in_reply_to` `$1`, and neither a `body` nor `m.mentions`

#### Scenario: Thread reply
- **WHEN** the user sends a message in the thread of `$root`
- **THEN** the clear part has the `m.thread` relation to `$root` as in an unencrypted room

#### Scenario: Edit
- **WHEN** the user edits `$1` in an encrypted room
- **THEN** the clear part has the `m.replace` relation to `$1`, and neither `m.new_content` nor a `body`

#### Scenario: Reaction
- **WHEN** the user reacts 👍 to `$1`
- **THEN** the clear part has the `m.annotation` relation to `$1` with the key `👍`

#### Scenario: Vote
- **WHEN** the user votes in the poll `$p`
- **THEN** the clear part has the `m.reference` relation to `$p` and no `m.selections`

### Requirement: Encryption not ready
When the helper is not ready, the user SHALL be refused to write or send a message, edit, sticker, reaction, vote or poll end in an encrypted room with the reason: `This room is encrypted; sending needs the encryption helper`, with the hint of "Hints to the install command", when it is not found, `This room is encrypted and encryption is still starting` while it starts or restarts, and `This room is encrypted and encryption is off` otherwise.

#### Scenario: Not installed
- **WHEN** the helper is not installed, `neoment-crypto-program` has its default value, and the user presses `RET` in an encrypted room
- **THEN** `This room is encrypted; sending needs the encryption helper (M-x neoment-crypto-install)` is shown and no compose buffer opens

#### Scenario: Passphrase question open
- **WHEN** the question about the passphrase was not answered yet and the user presses `r` in an encrypted room
- **THEN** `This room is encrypted and encryption is still starting` is shown

#### Scenario: Reaction with encryption off
- **WHEN** encryption is off and the user presses `a` on a message without own reactions in an encrypted room
- **THEN** `This room is encrypted and encryption is off` is shown and no emoji is asked for
