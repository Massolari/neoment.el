# Spec Delta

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
