# Spec Delta

## MODIFIED Requirements

### Requirement: Notification text
The title SHALL be the sender name when it equals the room name (DM). Otherwise it is `[<room>] <sender>`. The body SHALL be the message content, or `Encrypted message` for an encrypted message that is not decrypted. When the content is empty and the message has an attachment, the body SHALL be the attachment's file name when it is a non-empty string, otherwise `Sticker` for a sticker, else `Image`, `File`, `Audio`, `Video` or `Location` by attachment type, and `File` for any other type.

#### Scenario: Group message
- **WHEN** Alice writes "hi" in room "dev"
- **THEN** the title is `[dev] Alice` and the body `hi`

#### Scenario: Sticker with empty body
- **WHEN** Alice sends a sticker with an empty body and no file name in room "dev"
- **THEN** the title is `[dev] Alice` and the body `Sticker`

#### Scenario: Attachment with empty body and no file name
- **WHEN** Alice sends a video with an empty body whose file name is missing or empty
- **THEN** the body is `Video`

#### Scenario: Attachment with a file name
- **WHEN** Alice sends an image with an empty body and the file name `cat.png`
- **THEN** the body is `cat.png`

#### Scenario: Text wins over the attachment
- **WHEN** Alice sends an image whose body is `look at this`
- **THEN** the body is `look at this`

#### Scenario: Encrypted message
- **WHEN** Alice sends an encrypted message in room "dev" that cannot be decrypted, and the notification count rises
- **THEN** the title is `[dev] Alice` and the body `Encrypted message`

#### Scenario: Encrypted event with a plaintext body
- **WHEN** an `m.room.encrypted` event that cannot be decrypted carries a `body` `secret`
- **THEN** the notification body is `Encrypted message`

#### Scenario: Decrypted message
- **WHEN** Alice sends the encrypted message `hi` in room "dev", the notification count rises and the helper decrypts it
- **THEN** one notification is sent, with the title `[dev] Alice` and the body `hi`

## ADDED Requirements

### Requirement: Notification waits for the decryption
When the message to notify about is being decrypted, its notification SHALL be sent when the decryption ended, once, with the decrypted text or `Encrypted message`. The suppression rules SHALL be checked again then. When the helper is not ready, or the message could not be decrypted before, the notification SHALL be sent at once. A later decryption SHALL send no notification.

#### Scenario: Key arrives later
- **WHEN** a notification with `Encrypted message` was sent and the key of the message arrives a minute later
- **THEN** no second notification is sent

#### Scenario: Helper dies meanwhile
- **WHEN** the helper dies while the message to notify about is being decrypted
- **THEN** one notification with the body `Encrypted message` is sent

#### Scenario: Room selected meanwhile
- **WHEN** the user selects the room, with focus on Emacs, before the message is decrypted
- **THEN** no notification is sent

#### Scenario: Redacted meanwhile
- **WHEN** the message is redacted before it is decrypted
- **THEN** no notification is sent for it

#### Scenario: Old history
- **WHEN** history is loaded or the keys of old messages arrive
- **THEN** no notification is sent

### Requirement: No notification for encrypted relations alone
When a room's count rises and its complete timeline of that sync holds no new message but an encrypted edit, reaction or poll event, no notification SHALL be sent.

#### Scenario: Encrypted edit
- **WHEN** a sync brings only an encrypted edit for a room and its notification count rises
- **THEN** no notification is sent

#### Scenario: Messages left out by the server
- **WHEN** a limited timeline holds only an encrypted reaction and the notification count rises
- **THEN** a notification is sent as without the reaction
