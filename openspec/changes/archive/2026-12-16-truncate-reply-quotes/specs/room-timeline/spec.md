# Spec Delta

## MODIFIED Requirements

### Requirement: Message body rendering
The body SHALL be `formatted_content` converted to markdown, or else `content`, with NUL characters removed. A reply SHALL be prefixed by `┃ <replied sender>:` and, within the quote limit, each non-empty replied line as `┃ <line>`, in the comment face. Redacted and state messages SHALL render the whole header line, margin included, in the comment face. State messages have no time or name, and their margin is empty. Edited messages SHALL end their last line with ` (edited)` in the comment face.

#### Scenario: Edited reply
- **WHEN** Bob edits a reply to Alice
- **THEN** the body shows `┃ Alice:` and the quoted lines, then Bob's text ending in ` (edited)`

#### Scenario: Membership line
- **WHEN** Carol joins
- **THEN** a line `Membership: Carol joined the room` appears at column 0 of the text area in the comment face, with an empty margin

#### Scenario: Redacted message
- **WHEN** Bob's message is redacted
- **THEN** the margin shows Bob's time and name and the text area shows `[Redacted]`, all in the comment face

### Requirement: Attachment reply quotes
When the replied message's shown version has an attachment of any type, the line after `┃ <replied sender name>:` SHALL read `┃ <bubble>`, with the bubble text of the replied message itself (see Attachment bubbles). Each non-empty caption line within the quote limit SHALL follow as `┃ <line>`. A file name shown in the bubble SHALL NOT be repeated below it. This SHALL hold in room and thread buffers, whether or not the replied message is loaded.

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

#### Scenario: Long caption
- **WHEN** Bob replies to Alice's audio with a caption of four lines `one` to `four`, with the default limit
- **THEN** the quote shows `┃ Alice:`, the whole bubble, `┃ one`, `┃ two` and `┃ three…`

## ADDED Requirements

### Requirement: Reply quote limit
The option `neoment-reply-quote-max-lines` (default 3) SHALL limit the rows of quoted body text shown for a reply in room and thread buffers; the `┃ <sender>:` line and an attachment bubble are not counted and always show in full. When visible text is left out, and only then, the last quoted line shown SHALL end with `…`. `nil` SHALL mean no limit, and a number below 1 SHALL count as 1. A changed value SHALL apply on the next render.

#### Scenario: Long quote
- **WHEN** Bob replies `ok` to Alice's message of five lines `one` to `five`, with the default limit
- **THEN** the lines show `┃ Alice:`, `┃ one`, `┃ two`, `┃ three…`, then `ok`

#### Scenario: Quote within the limit
- **WHEN** the replied message has exactly three short lines
- **THEN** all three are shown without `…`

#### Scenario: No limit
- **WHEN** `neoment-reply-quote-max-lines` is nil
- **THEN** every non-empty line of the replied message is quoted

#### Scenario: Limit below one
- **WHEN** the limit is 0 and the replied message has two lines
- **THEN** the quote shows the sender line and the first line ending in `…`

#### Scenario: Quote not loaded
- **WHEN** the replied message is still being fetched
- **THEN** the quote is `┃ …`, as without a limit

### Requirement: Long lines in a reply quote
A quoted line SHALL count as one row for every 80 columns of visible text it has, rounded up. A line that does not fit in the rows left SHALL be cut at the last column that fits. Markup hidden by `neoment-room-hide-markup` SHALL NOT count as visible text, and the `* <name> ` prefix of a quoted emote SHALL NOT count. A line without visible text (only hidden markup, or only whitespace, no-break spaces included) SHALL take no rows and SHALL be left out of a cut quote.

#### Scenario: Short code block
- **WHEN** markup is hidden, the limit is 3 and the replied message is `one` followed by a fenced code block containing only `foo`
- **THEN** the quote is shown in full without `…`

#### Scenario: Code block with visible fences
- **WHEN** `neoment-room-hide-markup` is nil and the replied message is the same
- **THEN** the quote shows `one`, the opening fence and `foo…`

#### Scenario: Blank lines in a cut quote
- **WHEN** the limit is 3 and the replied message is `one`, a line with only a no-break space, `two`, `three` and `four`
- **THEN** the quote shows `one`, `two` and `three…`

#### Scenario: One huge paragraph
- **WHEN** the replied message is a single line of 1000 columns and the limit is 3
- **THEN** the quote shows its first 240 columns followed by `…` on one buffer line

#### Scenario: Long line after a short one
- **WHEN** the limit is 3 and the replied message is `hi` followed by a line of 500 columns
- **THEN** the quote shows `hi` and the first 160 columns of the second line followed by `…`

#### Scenario: Hidden link URL
- **WHEN** the replied message is `see [docs](<URL of 300 characters>)` with markup hidden
- **THEN** the quote is shown in full without `…`

### Requirement: Styling of a cut reply quote
The text shown in a cut quote SHALL keep the faces, links, mentions and hidden markup it has in the full quote, including when the cut falls inside a link or emphasis. The `…` SHALL be decoration, in the comment face, so copying the quote leaves it out.

#### Scenario: Cut inside bold text
- **WHEN** the cut falls inside a `**…**` span
- **THEN** the shown part stays bold and no raw `**` becomes visible

#### Scenario: Link in the shown part
- **WHEN** a link is in the part of the quote that is shown
- **THEN** `o` on it opens its full URL

#### Scenario: Copy a cut line
- **WHEN** the user copies the line shown as `┃ three…`
- **THEN** the copied text has no `…`

### Requirement: Expanded reply quotes persist
A reply quote the user expanded SHALL stay expanded in that buffer until the user cuts it again or the buffer is killed, across incoming events, `g`, and edits of the reply or of the replied message. Room and thread buffers SHALL each keep their own state. The state SHALL NOT be saved to disk.

#### Scenario: New event after expanding
- **WHEN** the user expanded a quote and a new message arrives
- **THEN** that quote is still shown in full and other long quotes are still cut

#### Scenario: Reply edited after expanding
- **WHEN** the user expanded the quote of Bob's reply and Bob edits the reply
- **THEN** the quote is still shown in full

#### Scenario: Buffer reopened
- **WHEN** the user kills the room buffer and opens the room again
- **THEN** long quotes are cut again
