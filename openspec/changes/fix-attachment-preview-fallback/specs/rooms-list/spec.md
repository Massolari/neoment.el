# Spec Delta

## MODIFIED Requirements

### Requirement: Last message preview
Except for spaces, each room SHALL have a preview line according to `neoment-rooms-display-last-message`:
- `message`: `<indent>  │ <content>`
- `sender_message`: two lines, sender then content
- `sender_message_inline`: `<sender>: <content>`
- `no`: no preview

Content is at most 40 columns (39 + `…`), with newlines turned into spaces; empty text with an attachment shows `<type icon> <filename or label>`. The sender is at most 15 columns (14 + `…`). Preview lines MUST NOT select a room.

#### Scenario: Long message
- **WHEN** the last message is 60 characters long
- **THEN** the preview shows its first 39 characters followed by `…`

#### Scenario: Cursor on preview
- **WHEN** the user presses RET on a preview line
- **THEN** `No room found on this line. Position the cursor directly over the room name.` is shown

## ADDED Requirements

### Requirement: Attachment preview without a file name
When the last message's text is empty and its attachment has no file name (missing or empty), the preview content SHALL be `<type icon> <label>` instead of nothing. The label SHALL be `Sticker` for a sticker, otherwise `Image`, `File`, `Audio`, `Video` or `Location` by attachment type, and `File` for any other type. An attachment with a file name SHALL keep showing `<type icon> <filename>`.

#### Scenario: Sticker with no text and no file name
- **WHEN** the last message is an `m.sticker` with an empty body, `info.mimetype` `image/webp` and no `filename`
- **THEN** the room's preview line shows the image icon followed by ` Sticker`

#### Scenario: Attachment with no text and no file name
- **WHEN** the last message is an `m.file` (or `m.image`, `m.audio`, `m.video`) with an empty body and no `filename`
- **THEN** the preview shows that type's icon followed by ` File` (or ` Image`, ` Audio`, ` Video`)

#### Scenario: Attachment with an empty file name
- **WHEN** the last message has an empty body and a video attachment whose `filename` is `""`
- **THEN** the preview shows the video icon followed by ` Video`

#### Scenario: Attachment with a file name and no text
- **WHEN** the last message has an empty body and an image attachment named `cat.png`
- **THEN** the preview shows the image icon followed by ` cat.png`

#### Scenario: Location with no text
- **WHEN** the last message is an `m.location` with an empty body
- **THEN** the preview shows the location icon followed by ` Location`
