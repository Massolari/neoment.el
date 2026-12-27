# Spec Delta

## MODIFIED Requirements

### Requirement: Encrypted message preview
When the last message of a room is an encrypted one, its preview SHALL show the decrypted message, open room or not, as for any message. While it is not decrypted, the preview SHALL show `Encrypted message` as the content, in every preview style, instead of an older message or the placeholder text.

#### Scenario: Newest message is encrypted
- **WHEN** a room's last readable message is `hi` and an encrypted message that cannot be decrypted follows it
- **THEN** the preview shows `Encrypted message`

#### Scenario: After a restart
- **WHEN** the session is restored and the room's saved last message is encrypted
- **THEN** the preview shows `Encrypted message`

#### Scenario: Decrypted in an unopened room
- **WHEN** a sync brings the encrypted message `lunch?` for a room that is not open, and the helper decrypts it
- **THEN** the preview changes to `lunch?`

#### Scenario: Edited in an unopened room
- **WHEN** an encrypted edit of that message to `dinner?` arrives and is decrypted
- **THEN** the preview changes to `dinner?`
