# Spec Delta

## ADDED Requirements

### Requirement: Attachment reply quotes
When the replied message's shown version has an attachment of any type, the line after `┃ <replied sender name>:` SHALL read `┃ <bubble>`, with the bubble text of the replied message itself (see Attachment bubbles). Each non-empty caption line SHALL follow as `┃ <line>`. A file name shown in the bubble SHALL NOT be repeated below it. This SHALL hold in room and thread buffers, whether or not the replied message is loaded.

#### Scenario: Reply to an audio message with an empty body
- **WHEN** Bob replies `ok` to Alice's `m.audio` with body `""`, no `filename`, a duration of 5000 ms and a size of 2048 bytes
- **THEN** the lines show `┃ Alice:`, `┃ ` followed by the bubble `  Audio │ 00:05 │ 2.00 KB`, then `ok`

#### Scenario: Reply to an audio message with a caption
- **WHEN** Bob replies `ok` to Alice's `m.audio` with body `Voice message` and no `filename`
- **THEN** the quote shows the audio bubble on one `┃ ` line and `┃ Voice message` on the next

#### Scenario: Reply to an audio file
- **WHEN** Bob replies to Alice's `m.audio` with body and `filename` `s.ogg`
- **THEN** the quoted bubble contains `Audio: s.ogg` and no `┃ s.ogg` line is shown

#### Scenario: Replied audio message not loaded
- **WHEN** the replied `m.audio` message is not loaded in the room and its fetch succeeds
- **THEN** the quote changes from `┃ …` to `┃ Alice:` and the audio bubble

#### Scenario: Redacted audio message
- **WHEN** Alice's replied audio message is redacted
- **THEN** the quote shows `┃ [Redacted]` and no bubble

### Requirement: Quoted bubble appearance
The bubble in a reply quote SHALL be decoration and keep its bubble faces. A reply quote SHALL NOT show an inline image. The bubble SHALL take one line, in the quote and in the replied message itself: each run of newlines in the file name is shown as one space.

#### Scenario: Reply to an image
- **WHEN** Bob replies to Alice's image with `filename` `cat.png` and body `look at this`
- **THEN** the quote shows the bubble `󰋩  Image: cat.png` and then `┃ look at this`, with no inline image in the quote

#### Scenario: Newline in the file name
- **WHEN** Bob replies to Alice's `m.audio` whose body and `filename` are both `a`, a newline and `b.ogg`
- **THEN** both the message and the quote show `Audio: a b.ogg` on one line, and no other line shows a part of the name

#### Scenario: Copy a quoted bubble line
- **WHEN** the user copies the line of a quoted audio bubble
- **THEN** the copied text does not contain the bubble
