# Spec Delta

## ADDED Requirements

### Requirement: New message while the encryption is checked
A new message sent to a room of unknown encryption SHALL show its local echo as being sent while the encryption is fetched. When the send is then refused, the echo SHALL become a failed message with the refusal as its reason, so its text can be sent again or discarded to the kill ring.

#### Scenario: Room turns out encrypted
- **WHEN** the user sends `hello` to a room of unknown encryption and the fetch answers 200
- **THEN** `hello` was never sent and is shown as not sent, with the refusal as the reason

#### Scenario: Check fails, then works
- **WHEN** the check of `hello` fails with a network error, the user presses `y` on it and the new fetch answers `404 M_NOT_FOUND`
- **THEN** `hello` is sent once

#### Scenario: Pressed again during the check
- **WHEN** the user presses `y` on the message while the encryption is being fetched
- **THEN** `This message is already being sent` is shown and the message is sent at most once

### Requirement: Edit while the encryption is checked
An edit sent to a room of unknown encryption SHALL keep its compose buffer, read-only as while it is being sent, during the fetch. When the send is refused the buffer SHALL become editable again with its text, and the reason SHALL be shown.

#### Scenario: Refused edit
- **WHEN** the user sends an edit to a room of unknown encryption and the fetch answers 200
- **THEN** no edit is sent, the refusal is shown and the compose buffer is editable with its text

### Requirement: Send key in an encrypted room
In a room known to be encrypted, `C-c C-c` SHALL show `This room is encrypted; Neoment cannot send encrypted messages yet`, send nothing, show no local echo, and keep the buffer open and editable with its text, reply or edited message, thread and attachment.

#### Scenario: Room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer, for a new message or an edit, the room then became encrypted, and they press `C-c C-c`
- **THEN** `This room is encrypted; Neoment cannot send encrypted messages yet` is shown, nothing is sent, no local echo is shown, and the compose buffer stays open and editable containing `hello`

## MODIFIED Requirements

### Requirement: Send a failed message again
Sending a failed message again SHALL send the same content with the same transaction id, so that a server that had received it does not create a second event, and mark it as being sent again. When the user can no longer send `m.room.message` in the room, it SHALL show `You do not have permission to post to this room` and keep the failed message. In a room known to be encrypted it SHALL show `This room is encrypted; Neoment cannot send encrypted messages yet` and keep the failed message.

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
- **WHEN** a message failed because its room turned out to be encrypted and the user presses `y` on it
- **THEN** the refusal is shown, nothing is sent, and the message stays in the timeline as not sent
