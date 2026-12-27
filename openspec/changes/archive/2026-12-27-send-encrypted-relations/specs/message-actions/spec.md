# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Reacting refused in an encrypted room`
- TO: `### Requirement: Reacting in an encrypted room`
- FROM: `### Requirement: Poll commands refused in an encrypted room`
- TO: `### Requirement: Poll commands in an encrypted room`
- FROM: `### Requirement: Placeholders cannot be edited or forwarded`
- TO: `### Requirement: Editing and forwarding encrypted messages`

## MODIFIED Requirements

### Requirement: Composing in an encrypted room
In a room known to be encrypted, `RET`, `r`, `y`, `t`, `e` and `S` SHALL work as in any other room when the helper is ready, and else show the reason of matrix-encryption "Encryption not ready", ask for nothing and send nothing. `u` and `U`, and `e` and `y` on a message with an attachment, SHALL show the refusal of "No plaintext in encrypted rooms" instead. `t` on a thread message SHALL always open the thread. Without permission to post, the permission error SHALL be shown instead.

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
- **WHEN** the user presses `S` in an encrypted room, picks a sticker and the helper is ready
- **THEN** the sticker is sent encrypted

#### Scenario: Sticker without a helper
- **WHEN** the user presses `S` in an encrypted room and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown and no sticker is asked for

#### Scenario: Edit the caption of a file
- **WHEN** the user presses `e` on their own message with an unencrypted image in an encrypted room
- **THEN** `This room is encrypted; Neoment cannot send attachments in it yet` is shown and no compose buffer opens

#### Scenario: Read a thread
- **WHEN** the user presses `t` on a placeholder that has thread replies
- **THEN** its thread buffer opens

### Requirement: Reacting in an encrypted room
In a room known to be encrypted, adding a reaction SHALL send it encrypted when the helper is ready, and else show the reason of matrix-encryption "Encryption not ready" and send nothing; when the message has no reaction of the user, `a` and `A` SHALL then refuse without asking. Removing the user's own reaction SHALL work with and without a helper, by a redaction that is not encrypted.

#### Scenario: Add a reaction
- **WHEN** the user presses `a` on a message without own reactions in an encrypted room, picks 👍 and the helper is ready
- **THEN** the reaction is sent encrypted, and its bubble shows once the event arrives through sync

#### Scenario: Add a reaction without a helper
- **WHEN** the user presses `a` on such a message and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown and no emoji is asked for

#### Scenario: Remove a reaction
- **WHEN** the user presses `RET` on the bubble of their own reaction in an encrypted room
- **THEN** the reaction is redacted, also when encryption is off

### Requirement: Poll commands in an encrypted room
In a room known to be encrypted, voting in a poll and ending one SHALL work as in any other room when the helper is ready, and send the event encrypted. Else they SHALL show the reason of matrix-encryption "Encryption not ready", ask for nothing, send nothing and leave the poll unchanged, and the end poll entry of the room command menu SHALL be inapt.

#### Scenario: Vote
- **WHEN** the user presses `RET` on a poll answer in an encrypted room and the helper is ready
- **THEN** the vote shows at once and is sent encrypted

#### Scenario: Failed vote
- **WHEN** the encryption of a vote fails
- **THEN** an error starting with `Error sending vote: ` is shown and the poll shows the user's previous vote again

#### Scenario: End
- **WHEN** the user ends their own poll in an encrypted room and confirms, and the helper is ready
- **THEN** the end is sent encrypted and the poll shows `Ended`

#### Scenario: Without a helper
- **WHEN** encryption is off and the user presses `RET` on a poll answer in an encrypted room
- **THEN** `This room is encrypted and encryption is off` is shown and the vote does not change

### Requirement: Editing and forwarding encrypted messages
`e` on the user's own decrypted message SHALL edit it as any other message. `e` SHALL show `Encrypted messages cannot be edited` on the user's own placeholder, and on their message that has decrypted parts when its room is not known to be encrypted. `w` on a placeholder SHALL show `Encrypted messages cannot be forwarded`. These refusals SHALL NOT open a buffer, ask for a room or send anything.

#### Scenario: Edit own placeholder
- **WHEN** the user presses `e` on a placeholder they sent from another client
- **THEN** `Encrypted messages cannot be edited` is shown

#### Scenario: Forward a placeholder
- **WHEN** the user presses `w` on a placeholder
- **THEN** `Encrypted messages cannot be forwarded` is shown and no room is asked for

#### Scenario: Edit own decrypted message
- **WHEN** the user presses `e` on a decrypted text message they sent, in an encrypted room with a ready helper
- **THEN** a compose buffer with its text opens, and sending it sends an encrypted edit

#### Scenario: Room not known to be encrypted
- **WHEN** the user presses `e` on their decrypted message in a room of unknown encryption
- **THEN** `Encrypted messages cannot be edited` is shown and no buffer opens

#### Scenario: Forward a decrypted message
- **WHEN** the user presses `w` on a decrypted text message and picks an unencrypted room
- **THEN** its text is sent there

### Requirement: Encrypted attachments are not sent again
`w` on a message with an encrypted attachment SHALL show `Encrypted attachments cannot be forwarded` and SHALL NOT ask for a room. `e` on the user's own message with an encrypted attachment, sent encrypted or in the clear, SHALL show `Messages with encrypted attachments cannot be edited` and open no buffer. An encrypted thumbnail of a plain attachment SHALL be left out when the attachment is sent again. Neither the key of a file nor the URL of its ciphertext SHALL be sent to a room.

#### Scenario: Forward an encrypted image
- **WHEN** the user presses `w` on a decrypted message with an encrypted image
- **THEN** `Encrypted attachments cannot be forwarded` is shown, no room is asked for and nothing is sent

#### Scenario: Edit a message with an encrypted attachment
- **WHEN** the user presses `e` on their own message, decrypted or sent in the clear, whose content has a usable `file`
- **THEN** `Messages with encrypted attachments cannot be edited` is shown and no buffer opens

#### Scenario: Plain video with an encrypted thumbnail
- **WHEN** a plain video with an encrypted thumbnail is forwarded
- **THEN** the sent `info` has no `thumbnail_url` and no `thumbnail_info`
