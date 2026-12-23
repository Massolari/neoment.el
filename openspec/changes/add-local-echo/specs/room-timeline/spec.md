# Spec Delta

## ADDED Requirements

### Requirement: Local echo position
Local echoes SHALL be shown after every received message, in the order in which they were first sent, whatever the local clock says. They SHALL NOT count as new messages for the unread marker, nor get read receipt lines.

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and then `two`, and the server confirms `two` first
- **THEN** `one` stays above `two` until an event replaces one of them, and each echo is replaced by its own event

#### Scenario: Message received meanwhile
- **WHEN** a message from Bob arrives while `hello` is being sent
- **THEN** Bob's message is shown above `hello`

#### Scenario: Room without loaded messages
- **WHEN** the user sends the first message of an empty room
- **THEN** its echo is shown under its date

### Requirement: Local echo appearance
An echo SHALL look like the final message, except that while it is being sent it is dimmed and ends with ` (sending...)`, and that after a failure it is followed by a line `Not sent: <reason>. Press y to send again or k to discard.` in an error face, naming the current keys of those commands. A period that ends the reason SHALL NOT be doubled. Once the server confirms it, it SHALL have no mark.

#### Scenario: State without color
- **WHEN** the user looks at a message being sent and at a failed one in a terminal without colors
- **THEN** the texts `(sending...)` and `Not sent:` tell them apart

#### Scenario: Confirmed before sync
- **WHEN** the server confirms a message and its event has not arrived yet
- **THEN** the message is shown as a normal message

#### Scenario: Rebound key
- **WHEN** the user binds the send again command to `Y` instead of `y`, and a message fails
- **THEN** its line says `Press Y to send again`

### Requirement: Local echo of a thread message
The echo of a thread message SHALL be shown in the thread's buffer. While that thread has no buffer, it SHALL be shown in the room buffer instead, followed by ` (in thread)`.

#### Scenario: Thread buffer open
- **WHEN** the user sends a message from a thread buffer
- **THEN** its echo is shown in the thread buffer and not in the room buffer

#### Scenario: New thread
- **WHEN** the user starts a thread with `t` from the room buffer and the send fails
- **THEN** the failed message is shown in the room buffer with ` (in thread)`, and `y` sends it to the thread

#### Scenario: Thread buffer closed
- **WHEN** the user closes the thread buffer that shows a failed message
- **THEN** the failed message is shown in the room buffer

### Requirement: Cursor when an echo is replaced
When the event of a local echo replaces it, the cursor and the window start SHALL stay where they are; a cursor or window start on the echo SHALL be on the same offset of the final message. A cursor at the end of the buffer, after an echo, SHALL stay at the end of that echo, or of its final message, when other messages are added.

#### Scenario: Cursor on the echo
- **WHEN** the cursor is on the third character of an echo, Bob's message was received after it was sent, and its event arrives
- **THEN** the cursor is on the third character of the final message

#### Scenario: Cursor on an older message
- **WHEN** the cursor is on an older message and an echo is added, fails or is replaced
- **THEN** the cursor and the window start do not change

#### Scenario: Cursor at the end of the buffer
- **WHEN** the cursor is at the end of the buffer, after the last of two failed messages, and a message from Bob arrives
- **THEN** Bob's message is shown above both, and the cursor is still at the end of the last failed message

### Requirement: Cursor when an echo leaves the buffer
When an echo is no longer shown in the buffer and nothing there replaces it, because it was discarded, its thread's buffer was opened, or its event is shown only in the thread, the cursor and window start SHALL stay on the same line and column, or the nearest ones that exist, and the window SHALL NOT become blank.

#### Scenario: Thread message replaced in the room buffer
- **WHEN** the cursor and the window start are on an echo marked ` (in thread)` in the room buffer, and its event arrives
- **THEN** both stay on the line where the echo was

#### Scenario: Last message discarded
- **WHEN** the window starts on a failed message at the end of the timeline and the user discards it
- **THEN** the window shows the last remaining line and the cursor is on it
