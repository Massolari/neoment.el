# Spec Delta

## MODIFIED Requirements

### Requirement: Placeholders cannot be edited or forwarded
`e` on the user's own message that was sent encrypted, decrypted or not, SHALL show `Encrypted messages cannot be edited`, whatever is known of the room's encryption, and `w` on a placeholder SHALL show `Encrypted messages cannot be forwarded`. Neither SHALL open a buffer, ask for a room or send anything.

#### Scenario: Edit own placeholder
- **WHEN** the user presses `e` on a placeholder they sent from another client
- **THEN** `Encrypted messages cannot be edited` is shown

#### Scenario: Forward a placeholder
- **WHEN** the user presses `w` on a placeholder
- **THEN** `Encrypted messages cannot be forwarded` is shown and no room is asked for

#### Scenario: Edit own decrypted message
- **WHEN** the user presses `e` on a decrypted text message they sent from another client
- **THEN** `Encrypted messages cannot be edited` is shown and no buffer opens

#### Scenario: Forward a decrypted message
- **WHEN** the user presses `w` on a decrypted text message and picks an unencrypted room
- **THEN** its text is sent there

## ADDED Requirements

### Requirement: Raw event of a decrypted message
On a decrypted message, `V` SHALL show the encrypted event as the server sent it and, below it, after the line `// Decrypted by Neoment, not part of the event on the server`, the decrypted type and content.

#### Scenario: Decrypted event
- **WHEN** the user presses `V` on a decrypted message
- **THEN** the buffer shows the event of type `m.room.encrypted` with its ciphertext, then that line, then the decrypted type and content
