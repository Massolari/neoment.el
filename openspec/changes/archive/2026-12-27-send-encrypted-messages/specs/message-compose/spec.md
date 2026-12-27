# Spec Delta

## MODIFIED Requirements

### Requirement: Send a failed message again
Sending a failed message again SHALL send the same content, in an encrypted room encrypted again, with the same transaction id, so that a server that had received it does not create a second event, and mark it as being sent again. When the user can no longer send `m.room.message` in the room, it SHALL show `You do not have permission to post to this room` and keep the failed message. In an encrypted room it SHALL be refused as in "Send key in an encrypted room", keeping the failed message.

#### Scenario: Answer lost
- **WHEN** a send of `hello` times out and the user sends it again
- **THEN** both requests have the same URL, transaction id included, and the same content

#### Scenario: Reply with an attachment
- **WHEN** a reply in a thread with the attachment `a.png` failed and the user sends it again
- **THEN** it is sent with the same body, reply target, thread and attachment, without a new upload

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` twice as two messages
- **THEN** the two requests have different transaction ids

#### Scenario: Room is encrypted
- **WHEN** a message with an attachment failed because its room turned out to be encrypted and the user presses `y` on it
- **THEN** the refusal is shown, nothing is sent, and the message stays in the timeline as not sent

#### Scenario: Answer lost in an encrypted room
- **WHEN** the send of the encrypted `hello` times out and the user presses `y` on it
- **THEN** both requests have the same URL, transaction id included, and neither holds `hello`

#### Scenario: Room encrypted after the failure
- **WHEN** `hello` failed with a network error in an unencrypted room, the room is then encrypted, and the user presses `y` on it with a ready helper
- **THEN** it is sent encrypted

### Requirement: New message while the encryption is checked
A new message sent to a room of unknown encryption SHALL show its local echo as being sent while the encryption is fetched. When the room turns out to be encrypted, a text message SHALL go on as an encrypted one. When the send is refused, the echo SHALL become a failed message with the refusal as its reason, so its text can be sent again or discarded to the kill ring.

#### Scenario: Room turns out encrypted
- **WHEN** the user sends `hello` to a room of unknown encryption, the fetch answers 200 and the helper is not ready
- **THEN** `hello` was never sent and is shown as not sent, with the reason

#### Scenario: Room turns out encrypted with a helper
- **WHEN** the user sends `hello` to a room of unknown encryption, the fetch answers 200 and the helper is ready
- **THEN** `hello` stays shown as being sent and is sent encrypted

#### Scenario: Check fails, then works
- **WHEN** the check of `hello` fails with a network error, the user presses `y` on it and the new fetch answers `404 M_NOT_FOUND`
- **THEN** `hello` is sent once

#### Scenario: Pressed again during the check
- **WHEN** the user presses `y` on the message while the encryption is being fetched
- **THEN** `This message is already being sent` is shown and the message is sent at most once

### Requirement: Send key in an encrypted room
In a room known to be encrypted, `C-c C-c` SHALL send a new message without an attachment as in any other room. For an edit or an attachment, or when the helper is not ready, it SHALL show the refusal of matrix-encryption "No plaintext in encrypted rooms" or "Encryption not ready", send nothing, show no local echo, and keep the buffer open and editable with its text, reply or edited message, thread and attachment.

#### Scenario: Room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for a new message, the room then became encrypted, the helper is ready, and they press `C-c C-c`
- **THEN** the compose buffer closes and `hello` is sent encrypted

#### Scenario: Edit in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for an edit, or with an attachment, the room then became encrypted, and they press `C-c C-c`
- **THEN** `This room is encrypted; Neoment can only send text messages and replies in it for now` is shown, nothing is sent, no local echo is shown, and the compose buffer stays open and editable containing `hello`

#### Scenario: Helper stopped while composing
- **WHEN** encryption is turned off while the user writes `hello` in an encrypted room, and they press `C-c C-c`
- **THEN** `This room is encrypted and encryption is off` is shown and the buffer stays open with `hello`

## ADDED Requirements

### Requirement: Local echo in an encrypted room
The local echo of a message for an encrypted room SHALL be shown as being sent from the send key until the server confirmed the encrypted event. When any step before that fails, it SHALL become a failed message with the reason, for sending it again or discarding it with the cursor on it.

#### Scenario: Key is being shared
- **WHEN** the room key of a message is being sent to the devices of the members
- **THEN** the message is shown as being sent, with its text

#### Scenario: Failed step
- **WHEN** fetching the members for `hello` fails with 500
- **THEN** `hello` is shown as not sent with a reason, and `k` on it puts `hello` in the kill ring

#### Scenario: Written to disk
- **WHEN** the session is saved while `hello` is being sent to an encrypted room
- **THEN** no file of Neoment holds `hello`
