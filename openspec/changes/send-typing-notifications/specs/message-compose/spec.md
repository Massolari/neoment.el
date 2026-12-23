# Spec Delta

## ADDED Requirements

### Requirement: Typing notification while composing
When the user changes the text of a compose buffer and it is not blank, the client SHALL send `PUT /_matrix/client/v3/rooms/{roomId}/typing/{userId}` with `{"typing": true, "timeout": 30000}` for the buffer's room, both ids percent-encoded. While the notice is active in that room, further changes SHALL send it again only when at least 20 seconds passed since it was last sent. Reply, thread and edit buffers SHALL send it for their room like any other. A failed typing request SHALL show no error.

#### Scenario: First change
- **WHEN** the user `@me:s` types `h` in a new compose buffer of room `!r:s`
- **THEN** `PUT /_matrix/client/v3/rooms/%21r%3As/typing/%40me%3As` is sent with `{"typing": true, "timeout": 30000}`

#### Scenario: Further changes within 20 seconds
- **WHEN** the user keeps typing for less than 20 seconds after `typing: true` was sent
- **THEN** no other typing request is sent

#### Scenario: Long message
- **WHEN** the user keeps typing without a pause of 10 seconds, and 20 seconds have passed since `typing: true` was sent
- **THEN** the next change sends `typing: true` again

#### Scenario: Thread message
- **WHEN** the user types in a compose buffer of a thread in `!r:s`
- **THEN** the typing notification is sent for `!r:s`

#### Scenario: Failed request
- **WHEN** the server answers a typing request with an error, such as `M_LIMIT_EXCEEDED`
- **THEN** no message is shown and the user can go on writing

### Requirement: End of the typing notification
While a typing notice is active, the client SHALL send `{"typing": false}` to the same endpoint once 10 seconds pass without a change, when the buffer's text becomes blank, or when the buffer is closed by sending, cancelling or killing it. It SHALL send it once per notice, and nothing when no notice is active. The next change to non-blank text SHALL send `typing: true` at once.

#### Scenario: Pause
- **WHEN** the user types and then makes no change for 10 seconds
- **THEN** `{"typing": false}` is sent once

#### Scenario: Typing after a pause
- **WHEN** `typing: false` was sent after a pause and the user types again
- **THEN** `typing: true` is sent at once

#### Scenario: Text cleared
- **WHEN** the user types `hi` and deletes it
- **THEN** `{"typing": false}` is sent

#### Scenario: Buffer closed
- **WHEN** the user types and then presses `C-c C-c` or `C-c C-k`, or kills the buffer
- **THEN** `{"typing": false}` is sent once and nothing more is sent for that notice

#### Scenario: Closed without typing
- **WHEN** the user opens a compose buffer and cancels it without changing its text
- **THEN** no typing request is sent

### Requirement: One typing notice at a time
The active typing notice SHALL belong to the compose buffer changed last. Clearing or closing another compose buffer SHALL NOT end it. When the user starts typing in a compose buffer of another room, the client SHALL send `typing: false` for the previous room and `typing: true` for the new one.

#### Scenario: Two compose buffers for one room
- **WHEN** the user types in a reply buffer, then in a thread buffer of the same room, and closes the reply buffer
- **THEN** no `typing: false` is sent until the notice of the thread buffer ends

#### Scenario: Moving to another room
- **WHEN** the user types in a compose buffer of `!a:s` and, within 10 seconds, in one of `!b:s`
- **THEN** `typing: false` is sent for `!a:s` and `typing: true` for `!b:s`

### Requirement: When no typing notification starts
The client SHALL NOT send `typing: true` when the room is not joined, when the user cannot send `m.room.message` in it, or for the text an edit is prefilled with. Quitting Neoment, logging out or losing the session SHALL drop the active notice without sending `typing: false`: the server ends it after its timeout.

#### Scenario: Read-only room
- **WHEN** the user types in a compose buffer after losing the permission to send `m.room.message` in its room
- **THEN** no `typing: true` is sent

#### Scenario: Edit prefill
- **WHEN** the user opens an edit of a message with content `hello` and changes nothing
- **THEN** no typing request is sent

#### Scenario: Quit while typing
- **WHEN** the user runs `neoment-quit` just after typing in a compose buffer
- **THEN** no typing request is sent while or after quitting

#### Scenario: Session ended while typing
- **WHEN** the session ends within 10 seconds of the user typing in a compose buffer that stays open
- **THEN** no `typing: false` is sent for the ended session

### Requirement: Typing notification option
The option `neoment-send-typing-notifications` SHALL turn typing notifications on (`t`, the default) or off (`nil`). When it is `nil`, the client SHALL send no `typing: true`. A notice already active when the option is turned off SHALL still be ended.

#### Scenario: Turned off
- **WHEN** `neoment-send-typing-notifications` is `nil` and the user writes and sends a message
- **THEN** no typing request is sent

#### Scenario: Turned off while typing
- **WHEN** the user turns the option off while a typing notice is active, and closes the compose buffer
- **THEN** `{"typing": false}` is sent
