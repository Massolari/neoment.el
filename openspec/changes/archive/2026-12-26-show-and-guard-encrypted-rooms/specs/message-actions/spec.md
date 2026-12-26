# Spec Delta

## ADDED Requirements

### Requirement: Composing refused in an encrypted room
In a room known to be encrypted, `RET`, `r`, `e`, `S`, `u`, `U`, `y`, and `t` on a message outside a thread SHALL show the refusal of matrix-encryption "No plaintext in encrypted rooms", ask for nothing, open no compose buffer and send nothing. `t` on a thread message SHALL still open the thread. Without permission to post, the permission error SHALL be shown instead.

#### Scenario: New message
- **WHEN** the user presses `RET` in an encrypted room
- **THEN** `This room is encrypted; Neoment cannot send encrypted messages yet` is shown and no compose buffer opens

#### Scenario: Sticker
- **WHEN** the user presses `S` in an encrypted room
- **THEN** the refusal is shown and no sticker is asked for

#### Scenario: Read a thread
- **WHEN** the user presses `t` on a placeholder that has thread replies
- **THEN** its thread buffer opens

### Requirement: Reacting refused in an encrypted room
In a room known to be encrypted, adding a reaction SHALL show the refusal and send nothing; when the message has no reaction of the user, `a` and `A` SHALL refuse without asking. Removing the user's own reaction SHALL still work.

#### Scenario: Add a reaction
- **WHEN** the user presses `a` on a message without own reactions in an encrypted room
- **THEN** the refusal is shown and no emoji is asked for

#### Scenario: Remove a reaction
- **WHEN** the user presses `RET` on the bubble of their own reaction in an encrypted room
- **THEN** the reaction is redacted

### Requirement: Poll commands refused in an encrypted room
In a room known to be encrypted, voting in a poll and ending one SHALL show the refusal, ask for nothing, send nothing and leave the poll unchanged. The end poll entry of the room command menu SHALL be inapt there.

#### Scenario: Vote
- **WHEN** the user presses `RET` on a poll answer in an encrypted room
- **THEN** the refusal is shown and the vote does not change

### Requirement: Forwarding to an encrypted room
The forward prompt SHALL offer encrypted rooms. Choosing a room known to be encrypted SHALL show the refusal, send nothing and stay in the current room.

#### Scenario: Forward to an encrypted room
- **WHEN** the user forwards a message and picks an encrypted room
- **THEN** the refusal is shown, no message is added there and the room is not opened

### Requirement: Placeholders cannot be edited or forwarded
`e` on the user's own placeholder SHALL show `Encrypted messages cannot be edited`, whatever is known of the room's encryption, and `w` on a placeholder SHALL show `Encrypted messages cannot be forwarded`. Neither SHALL open a buffer, ask for a room or send anything.

#### Scenario: Edit own placeholder
- **WHEN** the user presses `e` on a placeholder they sent from another client
- **THEN** `Encrypted messages cannot be edited` is shown

#### Scenario: Forward a placeholder
- **WHEN** the user presses `w` on a placeholder
- **THEN** `Encrypted messages cannot be forwarded` is shown and no room is asked for

### Requirement: Report a placeholder
Reporting a placeholder SHALL report the encrypted event, and the confirmation SHALL name its sender without quoting the placeholder text.

#### Scenario: Report
- **WHEN** the user presses `!` on Bob's placeholder
- **THEN** the confirmation asks to report the message from Bob, with no message text
