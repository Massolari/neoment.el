# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Encrypted attachments are not sent again`
- TO: `### Requirement: Encrypted attachments sent again`

## MODIFIED Requirements

### Requirement: Composing in an encrypted room
In a room known to be encrypted, `RET`, `r`, `y`, `t`, `e`, `S`, `u` and `U` SHALL work as in any other room when the helper is ready, and else show the reason of matrix-encryption "Encryption not ready", ask for nothing and send nothing. `e` and `y` on a message with an attachment that is not encrypted SHALL show the refusal of "No plaintext in encrypted rooms" instead. `t` on a thread message SHALL always open the thread. Without permission to post, the permission error SHALL be shown instead.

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
- **THEN** `This room is encrypted, but the file of this message is not` is shown and no compose buffer opens

#### Scenario: Read a thread
- **WHEN** the user presses `t` on a placeholder that has thread replies
- **THEN** its thread buffer opens

#### Scenario: Upload
- **WHEN** the user presses `u` in an encrypted room and the helper is ready
- **THEN** a file is asked for

### Requirement: Forwarding to an encrypted room
The forward prompt SHALL offer encrypted rooms. A text message, or one with an encrypted attachment, forwarded to one SHALL be sent encrypted. For a message with an attachment that is not encrypted, or when the helper is not ready, choosing a room known to be encrypted SHALL show the refusal, send nothing and stay in the current room.

#### Scenario: Forward to an encrypted room
- **WHEN** the user forwards a text message and picks an encrypted room, with a ready helper
- **THEN** its text is sent there encrypted

#### Scenario: Forward an attachment to an encrypted room
- **WHEN** the user forwards an unencrypted image and picks an encrypted room
- **THEN** `This room is encrypted, but the file of this message is not` is shown, no message is added there and the room is not opened

### Requirement: Editing and forwarding encrypted messages
`e` on the user's own decrypted message SHALL edit it as any other message. `e` SHALL show `Encrypted messages cannot be edited` on the user's own placeholder, and on their message that has decrypted parts or an encrypted attachment when its room is not known to be encrypted. `w` on a placeholder SHALL show `Encrypted messages cannot be forwarded`. These refusals SHALL NOT open a buffer, ask for a room or send anything.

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

### Requirement: Encrypted attachments sent again
Editing the caption of the user's own message with an encrypted attachment in a room known to be encrypted, and forwarding one to such a room, SHALL send the same `file` object encrypted, without a new upload, and keep the `info` as for a plain attachment. A thumbnail SHALL be left out when it is encrypted and its file is not, or the other way round.

#### Scenario: Forward an encrypted image
- **WHEN** the user presses `w` on a message with an encrypted image and picks another encrypted room, with a ready helper
- **THEN** the image is sent there encrypted, with the same `file` object and no upload, and that room opens

#### Scenario: Edit a message with an encrypted attachment
- **WHEN** the user presses `e` on their own message with the encrypted image `a.png` in an encrypted room, and sends the caption `new`
- **THEN** the edit is sent encrypted, its `m.new_content` has `body` `new` and the same `file` object, and the image is still shown

#### Scenario: Plain video with an encrypted thumbnail
- **WHEN** a plain video with an encrypted thumbnail is forwarded
- **THEN** the sent `info` has no `thumbnail_url` and no `thumbnail_info`

#### Scenario: Encrypted video with an encrypted thumbnail
- **WHEN** the caption of an encrypted video with an encrypted thumbnail is edited
- **THEN** the sent `info` has `thumbnail_file` and the size, dimensions and duration of the video

## ADDED Requirements

### Requirement: Encrypted attachments stay in encrypted rooms
When the room chosen for `w` on an encrypted attachment is not known to be encrypted, `This file is encrypted and can only be forwarded to an encrypted room` SHALL be shown, nothing SHALL be sent and the user SHALL stay in the current room. Neither the key of a file nor the URL of its ciphertext SHALL be sent to a room in plaintext.

#### Scenario: Forward to a room that is not encrypted
- **WHEN** the user presses `w` on a message with an encrypted image and picks a room that is unencrypted or of unknown encryption
- **THEN** `This file is encrypted and can only be forwarded to an encrypted room` is shown and nothing is sent

### Requirement: Locations cannot be forwarded
`w` on a location message SHALL show `Location messages cannot be forwarded`, whether the room is encrypted or not. It SHALL NOT ask for a room or send anything, since only the text would arrive, without the coordinates.

#### Scenario: Forward a location
- **WHEN** the user presses `w` on a location message
- **THEN** `Location messages cannot be forwarded` is shown, no room is asked for and nothing is sent
