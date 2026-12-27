# desktop-notifications Specification

## Purpose

Alerts the user through the operating system when relevant messages arrive. It follows the server's push rules, and never notifies for noise such as the initial sync or the user's own messages.

## Requirements

### Requirement: Suppression rules
Desktop notifications MUST NOT fire when:
- they are disabled
- during the first sync
- for the user's own messages or for state messages
- for the room shown in the current buffer while Emacs has focus

#### Scenario: Initial sync
- **WHEN** the first sync brings 100 unread messages
- **THEN** no desktop notification is sent

#### Scenario: Focused room
- **WHEN** a message arrives for the room in the selected window and the Emacs frame has focus
- **THEN** no notification is sent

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

### Requirement: Push-rule notifications
The client SHALL notify when a room's notification or highlight count increases. It uses that sync's newest incoming message for the room (the candidate). Without one, it uses the newest stored message after the read receipt and the room's last notification. If there is none, the title is the room name and the body `New notification`. Candidates clear at the start and end of each sync.

#### Scenario: Count increases without message
- **WHEN** a room's notification_count rises but no message for it is known
- **THEN** a notification titled with the room name and body `New notification` is sent

#### Scenario: Client replaced
- **WHEN** the user logs out and logs in again
- **THEN** per-room last-notification state and candidates are reset

#### Scenario: Count unchanged
- **WHEN** a message arrives but the counts do not increase
- **THEN** no notification is sent

### Requirement: Default handlers
The default handler SHALL use:
- Linux/BSD: D-Bus `notifications-notify` with app name `Neoment`, warning once if D-Bus is unavailable
- macOS: `osascript` `display notification` with title `Neoment` and the computed title as subtitle, passing the texts as arguments and never interpolating them into the script
- Windows: `w32-notification-notify`

The handler SHALL be customisable.

#### Scenario: Quotes in message on macOS
- **WHEN** a message body contains `"; do shell script "x`
- **THEN** the text is shown literally and nothing is executed

### Requirement: Redacted messages are not notification text
A message marked `was_redacted` (redacted live or already redacted on the server) SHALL NOT be used as the push-rule notification candidate or as the stored-message fallback. A candidate that is redacted before the notification is sent SHALL be skipped in favour of the sync's next newest incoming message, then the fallback. This SHALL hold for rooms that are not open, which store only their last message.

#### Scenario: Newer message already redacted
- **WHEN** one sync brings Bob's message `hi` and then a later server-redacted message, and the notification count rises
- **THEN** the desktop notification shows `hi`

#### Scenario: Candidate redacted in the same sync
- **WHEN** one sync brings Bob's message `hi`, then `spam`, then a redaction of `spam`, and the notification count rises
- **THEN** the desktop notification shows `hi`, not `[Redacted…]`, whether or not the room is open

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
