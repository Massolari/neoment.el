# Spec Delta

## ADDED Requirements

### Requirement: Encrypted attachments are not sent again
`w` on a message with an encrypted attachment SHALL show `Encrypted attachments cannot be forwarded` and SHALL NOT ask for a room. `e` on the user's own message that was sent in the clear and has an encrypted attachment SHALL show `Messages with encrypted attachments cannot be edited` and open no buffer. An encrypted thumbnail of a plain attachment SHALL be left out when the attachment is sent again. Neither the key of a file nor the URL of its ciphertext SHALL be sent to a room.

#### Scenario: Forward an encrypted image
- **WHEN** the user presses `w` on a decrypted message with an encrypted image
- **THEN** `Encrypted attachments cannot be forwarded` is shown, no room is asked for and nothing is sent

#### Scenario: Edit a message with an encrypted attachment
- **WHEN** the user presses `e` on their own unencrypted message whose content has a usable `file`
- **THEN** `Messages with encrypted attachments cannot be edited` is shown and no buffer opens

#### Scenario: Plain video with an encrypted thumbnail
- **WHEN** a plain video with an encrypted thumbnail is forwarded
- **THEN** the sent `info` has no `thumbnail_url` and no `thumbnail_info`
