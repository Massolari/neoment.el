# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Composing refused in an encrypted room`
- TO: `### Requirement: Composing in an encrypted room`

## MODIFIED Requirements

### Requirement: Composing in an encrypted room
In a room known to be encrypted, `RET`, `r`, `y` and `t` SHALL work as in any other room when the helper is ready, and else show the reason of matrix-encryption "Encryption not ready", open no compose buffer and send nothing. `e`, `S`, `u` and `U` SHALL show the refusal of matrix-encryption "No plaintext in encrypted rooms", ask for nothing and send nothing. `t` on a thread message SHALL always open the thread. Without permission to post, the permission error SHALL be shown instead.

#### Scenario: New message
- **WHEN** the user presses `RET` in an encrypted room and the helper is ready
- **THEN** a compose buffer opens

#### Scenario: Reply to an encrypted message
- **WHEN** the user presses `r` on a decrypted message or on a placeholder in an encrypted room and the helper is ready
- **THEN** a compose buffer for a reply to it opens

#### Scenario: Encryption off
- **WHEN** the user presses `RET` in an encrypted room and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown and no compose buffer opens

#### Scenario: Sticker
- **WHEN** the user presses `S` in an encrypted room
- **THEN** the refusal is shown and no sticker is asked for

#### Scenario: Read a thread
- **WHEN** the user presses `t` on a placeholder that has thread replies
- **THEN** its thread buffer opens

### Requirement: Forwarding to an encrypted room
The forward prompt SHALL offer encrypted rooms. A text message forwarded to one SHALL be sent encrypted. For a message with an attachment, or when the helper is not ready, choosing a room known to be encrypted SHALL show the refusal, send nothing and stay in the current room.

#### Scenario: Forward to an encrypted room
- **WHEN** the user forwards a text message and picks an encrypted room, with a ready helper
- **THEN** its text is sent there encrypted

#### Scenario: Forward an attachment to an encrypted room
- **WHEN** the user forwards an image and picks an encrypted room
- **THEN** the refusal is shown, no message is added there and the room is not opened
