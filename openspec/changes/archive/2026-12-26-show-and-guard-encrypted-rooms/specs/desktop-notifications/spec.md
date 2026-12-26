# Spec Delta

## MODIFIED Requirements

### Requirement: Notification text
The title SHALL be the sender name when it equals the room name (DM). Otherwise it is `[<room>] <sender>`. The body SHALL be the message content, or `Encrypted message` for an encrypted message, whose content is never read. When the content is empty and the message has an attachment, the body SHALL be the attachment's file name when it is a non-empty string, otherwise `Sticker` for a sticker, else `Image`, `File`, `Audio`, `Video` or `Location` by attachment type, and `File` for any other type.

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
- **WHEN** Alice sends an encrypted message in room "dev" and the notification count rises
- **THEN** the title is `[dev] Alice` and the body `Encrypted message`

#### Scenario: Encrypted event with a plaintext body
- **WHEN** an `m.room.encrypted` event carries a `body` `secret`
- **THEN** the notification body is `Encrypted message`
