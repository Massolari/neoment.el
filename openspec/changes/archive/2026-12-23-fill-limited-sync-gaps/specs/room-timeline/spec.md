# Spec Delta

## ADDED Requirements

### Requirement: Missing messages line
Every gap of a room SHALL be shown as one line at its place, above the first message after it, in the room buffer and in a thread buffer whose root is older. It SHALL say `Loading missing messages...` while it waits or loads, and otherwise `Messages are missing here. Press RET here to load them.` The line SHALL disappear when the gap is filled. It SHALL NOT be copied with messages, nor count as a message.

#### Scenario: Gap too long
- **WHEN** loading stopped at its limit between `$1` and `$300`
- **THEN** the line that offers `RET` is between `$1` and the oldest message loaded after it

#### Scenario: Gap filled
- **WHEN** the last page of a gap arrives
- **THEN** its line is gone, also when the page added no message

#### Scenario: Only hidden events after the gap
- **WHEN** a limited sync brings only a reaction, newer than every message shown
- **THEN** the line is shown after the last message

#### Scenario: Local echoes
- **WHEN** a gap is after the last received message, or no message is loaded, and a message is being sent
- **THEN** the line is shown above the echo of that message

#### Scenario: Thread buffer
- **WHEN** a gap is newer than the root of an open thread
- **THEN** the line is shown in the thread buffer too, and the skipped replies of that thread are shown there once loaded

### Requirement: Loading missing messages by key
`RET` on the missing messages line SHALL load up to 5 more pages of that gap, from where loading stopped, waiting behind the gaps that already wait. While it already waits or loads, `RET` SHALL show `Already loading`. When a load asked for by the user fails, the client SHALL show `Error loading missing messages: <e>`; a load the user did not ask for SHALL fail with the line only.

#### Scenario: Load more of a gap
- **GIVEN** the cursor is on the line of a gap whose loading stopped
- **WHEN** the user presses `RET` and the 5 pages do not fill it
- **THEN** their messages are shown below the line, and the cursor is still on the line, so `RET` can be pressed again

#### Scenario: Failure
- **WHEN** the user presses `RET` on the line and the request fails with `M_LIMIT_EXCEEDED`
- **THEN** the error is shown and the line offers `RET` again

### Requirement: Inserted messages keep positions
When messages or missing messages lines are inserted above the cursor or window start, both SHALL stay on the same text. A position on a line of no message SHALL keep its distance to the message before it, or, below them all, to the last message or missing messages line. One at the end of the buffer after a message SHALL stay at the end of it. Dates, sender headers, the unread marker and read receipts SHALL be placed as if the messages had always been loaded.

#### Scenario: Cursor at the end of the buffer
- **WHEN** the cursor is at the end of the buffer, after the last message, and three skipped messages are inserted above that message
- **THEN** the cursor is still at the end of the buffer

#### Scenario: Cursor on a message below the gap
- **WHEN** the cursor is on the fifth character of the message after the gap and the gap is filled
- **THEN** it is still on that character

#### Scenario: Cursor on the typing line
- **WHEN** the cursor is on the typing line after the last message and messages are inserted above that message
- **THEN** the cursor is still on the typing line

#### Scenario: Cursor on the missing messages line
- **WHEN** the cursor is on the missing messages line below a date separator, and messages of the day before are loaded below the line, which moves above that separator
- **THEN** the cursor is still on the missing messages line

#### Scenario: Missing messages line below the last message
- **WHEN** the cursor is on the typing line, the upgrade notice or the notice that the user cannot post, and a missing messages line appears after the last message and is then replaced by messages
- **THEN** the cursor is still on the same line

#### Scenario: Echo replaced by a skipped event
- **WHEN** the cursor is on the typing line below a local echo, and a gap page brings the event of that echo and places it above other messages
- **THEN** the cursor is still on the typing line

#### Scenario: Skipped messages from another day
- **WHEN** a gap between a message of Monday and one of Wednesday is filled with messages of Tuesday
- **THEN** one Tuesday separator is above them and one Wednesday separator is below them

#### Scenario: Unread marker
- **WHEN** the fully read marker is on the last message before the gap and the room's buffer is not selected
- **THEN** the unread marker is right after that message, above the skipped messages

#### Scenario: Writing a message
- **WHEN** a gap of the room is filled while the user writes in its compose buffer
- **THEN** the text, the cursor and the selected window do not change
