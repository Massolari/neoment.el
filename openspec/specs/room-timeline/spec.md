# room-timeline Specification

## Purpose

Shows a room or thread conversation in a read-only Emacs buffer with a fixed 31-column gutter (time and sender), date separators, rich replies, reactions, unread marker, typing and tombstone notices. It loads history, marks the room read, and re-renders without moving the cursor.

## Requirements

### Requirement: Room buffer naming
A room buffer SHALL be named `*neoment-room: <Space/Name>*`. The name SHALL NOT contain the room ID, except when the room's display name is not known yet (for example, a room opened right after joining, before the next sync); then `neoment-room-display-name` falls back to the room ID. When another buffer already has that name, Emacs' standard `<N>` suffix tells them apart.

#### Scenario: Room buffer name
- **WHEN** the user opens room `!r:s`, whose display name is `dev`, which is in no space
- **THEN** the buffer is named `*neoment-room: dev*`

#### Scenario: Two rooms with the same display name
- **WHEN** the user opens two different rooms that are both displayed as `dev`
- **THEN** the buffers are named `*neoment-room: dev*` and `*neoment-room: dev*<2>`, and each one shows its own room

### Requirement: Room buffer reuse and initial content
If the room's buffer already exists, opening the room again SHALL show and re-render it. The initial content of a new room buffer SHALL be `Loading...`.

#### Scenario: Reopen existing room
- **WHEN** the user opens a room whose buffer already exists
- **THEN** that buffer is displayed and no second buffer is created

#### Scenario: Initial content
- **WHEN** a room buffer is created before its first render
- **THEN** its text is exactly `Loading...`, starting at column 0 of the text area

### Requirement: Room buffer display
The room buffer SHALL use visual line wrapping, no line numbers and a highlighted current line. Room and thread buffers SHALL have a 29-column left margin in every window that shows them. Wrapped continuation lines SHALL start at column 0 of the text area, with no other prefix. The header line SHALL be `<room name>`, plus ` - <topic>` when there is a topic. Thread buffers SHALL show `🧵 Thread in <name>`.

#### Scenario: Header with topic
- **WHEN** the room "dev" has topic "Daily chat"
- **THEN** the header line shows `dev - Daily chat`

#### Scenario: Left margin
- **WHEN** a room buffer is shown in a window
- **THEN** that window's left margin is 29 columns wide

#### Scenario: Soft-wrapped line
- **WHEN** a message line is longer than the window's text area
- **THEN** its wrapped part starts after the gap, at column 0 of the text area, and the margin beside it is empty

### Requirement: Opening loads data
Opening a room buffer SHALL start tracking the room, load the first history page unless the room is tracked with a history token, fetch `GET /rooms/<r>/joined_members` for members and display names, and re-render on arrival. Killing a room or thread buffer SHALL stop tracking and release the room's data only when no other room or thread buffer of the room is live. A history page requested before the room last stopped being tracked SHALL be ignored, while its caller is still told it arrived.

#### Scenario: Kill room buffer
- **WHEN** the user kills a room buffer and no thread buffer of that room is open
- **THEN** the room is untracked and keeps only its last message

#### Scenario: Kill room buffer while its thread buffer is open
- **WHEN** a room buffer and a thread buffer of the same room are open, and the user kills the room buffer
- **THEN** the room stays tracked, keeps its messages and raw events, the thread buffer still shows the thread root and its replies, and the room list no longer shows the room under Buffers

#### Scenario: Kill the last thread buffer after the room buffer
- **WHEN** the room buffer was killed while a thread buffer of the same room stayed open, and the user then kills that thread buffer
- **THEN** the room is untracked and keeps only its last message

#### Scenario: Kill a thread buffer while the room buffer is open
- **WHEN** a room buffer and a thread buffer of the same room are open, and the user kills the thread buffer
- **THEN** the room stays tracked

#### Scenario: History page arrives after the room was closed
- **WHEN** a history page of a room is still loading, the user kills the last room or thread buffer of that room, and the page then arrives
- **THEN** the page is ignored: the room keeps only its last message and no history token, and opening the room again loads its newest messages

#### Scenario: History page arrives after the room was closed and reopened
- **WHEN** a history page of a room is still loading, the user kills the last room or thread buffer of that room and opens the room again, and the first page arrives before the page of the new buffer
- **THEN** the first page is ignored, the new buffer still waits for its own page, and that page shows the room's newest messages

#### Scenario: History page arrives while only a thread buffer stays open
- **WHEN** a history page of a room is loading, the user kills the room buffer while a thread buffer of that room stays open, and the page then arrives
- **THEN** the page is applied, as the room stayed tracked

### Requirement: Message header line
For the first line of each non-state message, the left margin SHALL show `HH:MM:SS`, a space, the sender name right-aligned and truncated to 19 columns (bold, with a per-room colour from a cycle of 20 faces assigned in order of first appearance), and a space. That is 29 columns in total. Time and sender SHALL NOT be buffer text. Content SHALL start at column 0 of the text area. Later lines SHALL have an empty margin. Lines that are only whitespace SHALL become empty.

#### Scenario: Short name alignment
- **WHEN** Alice sends "hi" at 09:12:44
- **THEN** the margin shows `09:12:44               Alice ` and the text area of that line shows `hi`

#### Scenario: Long name truncation
- **WHEN** the sender name is 25 characters long
- **THEN** only its first 19 characters appear in the margin

#### Scenario: Multi-line message
- **WHEN** Alice sends a message with two lines
- **THEN** the second line shows its text at column 0 of the text area and its margin is empty

### Requirement: Sender name display width
The 19-column sender name limit in the margin of the message header line SHALL be measured as displayed width, counting composed glyphs (emoji with variation selectors, ZWJ sequences, combining marks) as they display. Truncation SHALL keep only whole glyphs. Rendering a message header SHALL NOT fail for any sender name, and the margin text SHALL stay 29 columns wide.

#### Scenario: Name of emoji with variation selectors
- **WHEN** the sender name is twenty `❤️` (heart + U+FE0F, each displayed 2 columns wide)
- **THEN** the room renders without error
- **AND** the margin shows whole `❤️` glyphs taking at most 19 columns, right-aligned with leading spaces so the margin text is 29 columns

#### Scenario: Wide characters that do not fill the column exactly
- **WHEN** the sender name is twenty fullwidth characters, each 2 columns wide
- **THEN** the margin shows nine of them (18 columns) preceded by one space

#### Scenario: Name of ZWJ emoji sequences
- **WHEN** the sender name is a series of ZWJ family emoji (e.g. `👨‍👩‍👧‍👦`)
- **THEN** each family shows whole or not at all, and the margin text is 29 columns wide

### Requirement: Decorations excluded from copy
Time, sender, separators, icons and bubbles SHALL be marked as decoration or be shown outside the buffer text. Copying text from the room buffer MUST leave them out, so only message content is copied. Every line SHALL map to its owning message.

#### Scenario: Copy a message line
- **WHEN** the user copies the line where Alice's `hi` (sent at 09:12:44) is shown
- **THEN** the kill ring receives `hi`

### Requirement: Thread filtering
The room buffer SHALL hide messages that have `thread_root_id`. A thread buffer SHALL show the root and the messages in that thread. In the room buffer, a root with `thread_replies_count > 0` SHALL show a bubble line `↳ <n> reply` or `↳ <n> replies`.

#### Scenario: Root with replies
- **WHEN** a root has 3 thread replies
- **THEN** the room buffer shows the root followed by a `↳ 3 replies` bubble and none of the replies

### Requirement: Date separators
When the date (`%A %B %d, %Y`) changes, a separator SHALL appear: 60 columns with ` <date> ` centred between `─`, starting at column 0 of the text area, with an empty margin. For the first message it goes on line 1, which is otherwise empty. For later messages it goes on its own line above the message header.

#### Scenario: Day change
- **WHEN** consecutive messages are on 22 and 23 November 2026
- **THEN** a separator containing ` Monday November 23, 2026 ` appears before the second message

#### Scenario: Separator layout
- **WHEN** a date separator is shown
- **THEN** its line starts with `─` at column 0 of the text area and has no `├` and no leading spaces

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

### Requirement: Emote messages
A message whose shown version has msgtype `m.emote` and no attachment SHALL start its first body line (after any reply quote) with `* <sender name> `, the name in the sender's per-room name face. That prefix SHALL be decoration, so copying the line yields only the body. Later body lines SHALL have no prefix. The header margin SHALL be unchanged.

#### Scenario: Emote shows the sender prefix
- **WHEN** Alice sends an `m.emote` with body `waves` at 09:12:44
- **THEN** the margin shows `09:12:44               Alice ` and the text area of that line shows `* Alice waves`
- **AND** `Alice` in the text area has the same face as `Alice` in the margin

#### Scenario: Copy an emote line
- **WHEN** the user copies the line showing Alice's emote `* Alice waves`
- **THEN** the kill ring receives `waves`

#### Scenario: Multi-line emote
- **WHEN** Alice sends an `m.emote` whose body has the lines `waves` and `again`
- **THEN** the first line shows `* Alice waves` and the second shows `again` at column 0 of the text area

#### Scenario: Formatted emote keeps its styling
- **WHEN** Alice sends an `m.emote` with `formatted_body` `<strong>waves</strong>`
- **THEN** the line shows `* Alice waves` and `waves` has the face `neoment-bold`

#### Scenario: Emote that replies to a message
- **WHEN** Bob sends an `m.emote` with body `nods` replying to Alice's `hi`
- **THEN** the lines show `┃ Alice:`, `┃ hi`, then `* Bob nods`

#### Scenario: Edited emote
- **WHEN** Alice edits her `m.emote` `waves` with an `m.new_content` of msgtype `m.emote` and body `waves hello`
- **THEN** the line shows `* Alice waves hello (edited)`

#### Scenario: Edit turns an emote into text
- **WHEN** Alice edits her `m.emote` `waves` with an `m.new_content` of msgtype `m.text` and body `hello`
- **THEN** the line shows `hello (edited)` with no `* Alice ` prefix

#### Scenario: Redacted emote
- **WHEN** Alice's `m.emote` is redacted
- **THEN** the text area shows `[Redacted]` with no `* Alice ` prefix

#### Scenario: Emote in a thread buffer
- **WHEN** Alice sends an `m.emote` `waves` in a thread and the thread buffer is shown
- **THEN** that line shows `* Alice waves`

### Requirement: Notice messages
A message whose shown version has msgtype `m.notice` and no attachment SHALL render its body lines with the customizable face `neoment-notice`, which SHALL differ from the default face and from `neoment-comment`. Faces that body styling, links and mentions give SHALL take precedence over it. Reply-quote lines, ` (edited)`, reactions and the margin SHALL keep their own faces.

#### Scenario: Notice is muted
- **WHEN** a bot sends an `m.notice` with body `Build passed`
- **THEN** the text area shows `Build passed` with the face `neoment-notice`

#### Scenario: Plain text is not muted
- **WHEN** Alice sends an `m.text` with body `hi`
- **THEN** `hi` does not have the face `neoment-notice`

#### Scenario: Notice with markdown keeps its styling
- **WHEN** a bot sends an `m.notice` with `formatted_body` `Build <strong>failed</strong>`
- **THEN** `failed` has the face `neoment-bold` and is still shown with `neoment-notice` beneath it

#### Scenario: Notice that replies to a message
- **WHEN** a bot sends an `m.notice` `ok` replying to Alice's `deploy`
- **THEN** `┃ deploy` keeps the comment face without `neoment-notice`, and `ok` has `neoment-notice`

#### Scenario: Edit turns a notice into text
- **WHEN** notice `$n` with body `ok` is edited by its sender with an `m.new_content` of msgtype `m.text` and body `fine`
- **THEN** `fine` does not have the face `neoment-notice`

### Requirement: Emote reply quotes
When the replied message's shown version has msgtype `m.emote` and no attachment, the first quoted body line SHALL read `┃ * <replied sender name> <line>`, after the `┃ <replied sender name>:` line. The `* <name> ` part SHALL be decoration. Quotes of other msgtypes, including `m.notice`, SHALL be unchanged.

#### Scenario: Reply to an emote
- **WHEN** Bob replies `hi` to Alice's `m.emote` `waves`
- **THEN** the lines show `┃ Alice:`, `┃ * Alice waves`, then `hi`

#### Scenario: Reply to a notice
- **WHEN** Alice replies `thanks` to a bot's `m.notice` `Build passed`
- **THEN** the quote shows `┃ Build passed` in the comment face, without `neoment-notice`

### Requirement: Attachment bubbles
An attachment SHALL render as a bordered bubble on the first body line, one of: `󰋩  Image[: f]`, `󰈙  File[: f] │ <size>`, `  Audio[: f] │ <dur> │ <size>`, `  Video[: f] │ <dur> │ <size>`, `󰍎  Location`. An empty `filename` counts as none. A caption (body) different from the filename goes on the next line. Size is `%.2f` + B/KB/MB/GB/TB (base 1024) or `?.? B`. Duration is `mm:ss`/`hh:mm:ss` or `--:--`.

#### Scenario: File size
- **WHEN** a file attachment is 1536 bytes named `a.pdf`
- **THEN** the bubble reads `󰈙  File: a.pdf │ 1.50 KB`

#### Scenario: Unknown duration
- **WHEN** an audio attachment has no duration
- **THEN** the bubble shows `--:--`

#### Scenario: Filename taken from body
- **WHEN** an image has no `filename` but its body is `cat.png` with mimetype `image/png`
- **THEN** the bubble reads `󰋩  Image: cat.png` and no caption line is added

#### Scenario: No filename at all
- **WHEN** an image has no filename and its body is `look at this`
- **THEN** the bubble reads `󰋩  Image` and `look at this` appears on the next line

#### Scenario: Empty filename counts as none
- **WHEN** an image has `filename` `""` and its body is `cat.png` with mimetype `image/png`
- **THEN** the bubble reads `󰋩  Image: cat.png` and no caption line is added, matching the attachment name of the edit prefill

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

### Requirement: Reaction line
After the body, a line SHALL show one bubble per reaction key, `<label>` or `<label> <n>` when n > 1, with no spaces between bubbles. The label is the key itself, except for keys that count as mxc URIs, whose label is described in Custom reaction label. Keys the user reacted with SHALL use the active bubble faces.

#### Scenario: Own reaction highlighted
- **WHEN** the user and one other person reacted 👍
- **THEN** the bubble reads `👍 2` in the active faces

#### Scenario: Custom reaction never shows its URL
- **WHEN** two people reacted with the key `mxc://matrix.org/rWyM` and shortcode `:fire_cat:`
- **THEN** the bubble reads `:fire_cat: 2` and no part of `mxc://matrix.org/rWyM` is in the buffer text

### Requirement: Reaction bubble edges match the line
In GUI frames that can display SVG images, the left cap, content background and right cap of every reaction bubble SHALL cover the same rows, from the top to the bottom of the reaction line, whatever glyphs the line contains. Each cap SHALL stay one column wide, keep the shape of the edge in use (rounded, or the `▐`/`▌` half block) and the border face colours, and the buffer text SHALL stay unchanged.

#### Scenario: Emoji reaction in a GUI frame
- **WHEN** a message has a ❤️ reaction and the room is shown in a GUI frame with SVG support
- **THEN** both caps of the ❤️ bubble have the same top and bottom as its content background, and the bubble text still reads `❤️` between the two edge characters

#### Scenario: Mixed bubbles on one line
- **WHEN** a reaction line holds a ❤️ bubble and a `:party:` text bubble
- **THEN** the caps of both bubbles are as tall as the line, so neither bubble shows a step

#### Scenario: Fallback edges
- **WHEN** U+E0B6 cannot be displayed and the edges fall back to `▐` and `▌`
- **THEN** the caps keep the half-block shape and also cover the full line height

#### Scenario: Text-only line keeps its height
- **WHEN** a reaction line holds only text labels or custom reaction images
- **THEN** the line is no taller than a text line

#### Scenario: Terminal or no SVG
- **WHEN** the room is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the bubbles use the edge characters as glyphs, as before, with no `display` property on them

#### Scenario: Theme switch keeps cap colours
- **WHEN** the user loads a different theme after the reaction line was rendered
- **THEN** the caps take the new bubble and default background colours without a re-render

### Requirement: Mentions and emoticons
Markdown links to `https://matrix.to/#/@user:server` SHALL use `neoment-mention`, or `neoment-mention-user` when they point at the current user. `[img: <title>](mxc://...)` SHALL use `neoment-emoticon`. Only `mxc://` URLs count as emoticons.

#### Scenario: Self mention
- **WHEN** a message mentions the current user
- **THEN** that link text has the face `neoment-mention-user`

### Requirement: Unread marker
After the message whose id equals `fully_read`, if any visible non-redacted, non-state messages follow it, the buffer SHALL show a 60-column rule containing `  New messages  ` framed by the down-arrow-circle icon, in the separator face. It SHALL start at column 0 of the text area, with an empty margin.

#### Scenario: Only state after marker
- **WHEN** only membership messages follow the fully-read message
- **THEN** no "New messages" marker is shown

#### Scenario: Marker layout
- **WHEN** the "New messages" marker is shown
- **THEN** its line starts with `─` at column 0 of the text area and has no `├` and no leading spaces

### Requirement: Unread marker fallback
When no rendered message has the `fully_read` id as its effective id (the original id of an edited message), the "New messages" marker SHALL go after the newest rendered message whose timestamp is at or before that of the `fully_read` event, when that timestamp is known (event loaded, pending, or timestamp kept). When it is unknown, or no rendered message is at or before it, no marker SHALL be shown. The marker still requires a visible non-redacted, non-state message after it.

#### Scenario: Fully-read event has no message
- **GIVEN** messages A (09:00) and C (09:10) are rendered, and a loaded reaction event R sent at 09:05 has no message of its own
- **WHEN** `fully_read` is R's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fallback anchor followed only by state
- **GIVEN** message A (09:00) and a membership message (09:10) are rendered, and a loaded reaction event R was sent at 09:05
- **WHEN** `fully_read` is R's id
- **THEN** no "New messages" marker is shown

#### Scenario: Fully-read event is the latest edit of a message
- **GIVEN** message A (09:00) was edited by event E sent at 09:07, and message C (09:10) follows
- **WHEN** `fully_read` is E's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fully-read event is a hidden thread reply
- **GIVEN** the main timeline shows A (09:00) and C (09:10), and thread reply T (09:05) is not shown in it
- **WHEN** `fully_read` is T's id
- **THEN** the main buffer shows the "New messages" marker after A and before C

#### Scenario: Fully-read event is pending
- **GIVEN** messages A (09:00) and C (09:10) are rendered, and a reaction R sent at 09:05 is held as pending because its target has not arrived
- **WHEN** `fully_read` is R's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fully-read event not loaded but its timestamp was kept
- **GIVEN** messages A (09:00) and C (09:10) are rendered, the reaction R is not loaded, and 09:05 was kept as R's timestamp
- **WHEN** `fully_read` is R's id
- **THEN** the "New messages" marker appears after A and before C

#### Scenario: Fully-read event is unknown
- **WHEN** `fully_read` is an id with no loaded or pending event, no message and no kept timestamp
- **THEN** no "New messages" marker is shown

#### Scenario: Fully-read event is older than every rendered message
- **WHEN** the `fully_read` event is loaded but older than the first rendered message
- **THEN** no "New messages" marker is shown

### Requirement: Tombstone and typing
A tombstoned room SHALL end with an empty line and then, in the tombstone face, `<body>`, `New room: <replacement>` and `Press RET here or <key> to go to the new room.`, where `<key>` is the current key of `neoment-room-goto-replacement` (`]` by default). When users other than the current user are typing, a final line `Typing: A, B` naming them in the comment face SHALL appear. These lines SHALL start at column 0 of the text area, with an empty margin.

#### Scenario: Typing users
- **WHEN** Alice and Dave are typing
- **THEN** the last line is exactly `Typing: Alice, Dave`

#### Scenario: Current user and another user typing
- **WHEN** the current user and Alice are typing
- **THEN** the last line is exactly `Typing: Alice`

#### Scenario: Only the current user typing
- **WHEN** the current user is the only one typing, in Neoment or another client
- **THEN** no typing line is shown

#### Scenario: Tombstone lines
- **WHEN** the room is tombstoned with replacement `!new:s`
- **THEN** the buffer ends with an empty line, the tombstone body, `New room: !new:s` and `Press RET here or ] to go to the new room.`, each starting at column 0 of the text area

### Requirement: Stable re-render
Re-rendering MUST keep the cursor on the same message and offset, and keep the window start. New messages MUST NOT make the cursor jump. On the first page load (no previous `prev_batch`) with the buffer visible, the cursor SHALL move to the last line. `revert-buffer` (`g`) SHALL re-render.

#### Scenario: Message arrives while reading
- **WHEN** the cursor is on an older message and a new message arrives
- **THEN** the cursor stays on the same message and column

#### Scenario: Message under the cursor is edited
- **GIVEN** the cursor is on the body of a message that is not the last one
- **WHEN** an edit of that message arrives, sent by the user or by another user, and the buffer re-renders
- **THEN** the cursor stays on that message, at the same offset when the edited message is still long enough, else at its last character
- **AND** the cursor does not move to the end of the buffer

#### Scenario: Message edited again
- **GIVEN** the cursor is on a message that was already edited
- **WHEN** another edit of that message arrives and the buffer re-renders
- **THEN** the cursor stays on that message

#### Scenario: Window start on an edited message
- **GIVEN** the room buffer is shown in a window whose first line is on a message, and the window's point is on that message too
- **WHEN** an edit of that message arrives and the buffer re-renders
- **THEN** the window still starts on that message and its point stays on that message

### Requirement: History pagination
Loading history SHALL `GET /rooms/<r>/messages?limit=20&dir=b&from=<token>` for the timeline the buffer shows: the `prev_batch` or sync token live, the window's backward token detached. A present `end` sets that token, a missing one `End`. An empty chunk with `end` SHALL fetch the next page. Messages: `Loading more messages...`, then `Messages loaded` or `Error loading more messages: <e>`. At `End`: `No more messages to load`.

#### Scenario: Start of history
- **WHEN** the user loads more and `prev_batch` is `End`
- **THEN** `No more messages to load` is shown and no request is sent

#### Scenario: Page size of a jump to date
- **WHEN** a jump to date finds an event that is not loaded
- **THEN** no history page is requested for it; one context request is sent instead

#### Scenario: Older messages of a window
- **WHEN** the user presses `P` in a detached view whose backward token is `t1`
- **THEN** the request has `from=t1`, the page is shown above the window, and the live timeline's `prev_batch` does not change

#### Scenario: Start of the room in a window
- **WHEN** a backward page of a window has no `end`
- **THEN** the next `P` shows `No more messages to load` and sends no request

### Requirement: Automatic read marking
When the buffer is entered, and after each update while it is visible, the client SHALL do two things. If `unread` is set, it clears it (see Clearing the marked unread flag) and refreshes the list. If the room is unread with last activity and no hold set by `m` covers its unread activity, it `POST /rooms/<r>/read_markers` with `m.read` and `m.fully_read` = last activity id, updating local state (a local receipt) before the response arrives and re-rendering.

#### Scenario: Enter unread room
- **WHEN** the user switches to the buffer of an unread room
- **THEN** read markers are sent and the room list badge disappears immediately

#### Scenario: Enter unread room while held
- **WHEN** the user pressed `m` in the buffer of an unread room and switches back to it with no newer message from another user
- **THEN** no read markers are sent and the room stays unread

### Requirement: Clearing the marked unread flag
Automatic read marking SHALL clear the `unread` flag locally and set the `m.marked_unread` room account data to `{unread:false}` with `PUT /user/<u>/rooms/<r>/account_data/m.marked_unread`, ids URL-encoded, never as a timeline event. On failure it SHALL show `Failed to mark room '<n>' as read: <e>` and SHALL NOT retry until the flag is set again.

#### Scenario: Enter a room marked unread
- **WHEN** the user `@me:s` switches to the buffer of the room `!r:s`, which is marked unread
- **THEN** a `PUT` to `/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread` with `{"unread": false}` is sent and no `/send/m.marked_unread/` request is sent

#### Scenario: Clearing the flag fails
- **WHEN** the user switches to the buffer of the room `dev`, which is marked unread, and the account data request fails with `M_FORBIDDEN`
- **THEN** `Failed to mark room 'dev' as read: M_FORBIDDEN` is shown once, and later updates of the visible buffer send no further account data request

### Requirement: Hover popups
When a command leaves the cursor on a reaction, the client SHALL at once show a popup near the cursor. It has the reaction label (emoji name from the emoji table, or the key) in bold, an empty line, and the display names of the reactors. For `mxc://` keys in GUI frames, it also shows the image (8 lines). On an `mxc://` emoticon in a GUI frame, it SHALL show the bold title and the image. Leaving it or the buffer SHALL close it at once. Without popup support the text goes to the echo area.

#### Scenario: Terminal frame
- **WHEN** the cursor rests on a 👍 reaction in `emacs -nw`
- **THEN** the echo area shows the emoji label and the reactors' names

#### Scenario: Shown with no delay
- **WHEN** a cursor motion command ends with the cursor on a 👍 reaction in a GUI frame
- **THEN** the popup is shown before Emacs is idle, with no timer started for it

#### Scenario: Moving off closes it
- **WHEN** a popup is shown for a reaction and the next command moves the cursor to plain text
- **THEN** the popup is hidden when that command ends and no new popup is shown

#### Scenario: Fast movement
- **WHEN** the user holds a motion key so the cursor crosses several reactions and stops on plain text
- **THEN** no popup frame is left visible, and no popup image download is started for a reaction the cursor only crossed while the key was held

#### Scenario: Image keeps the border
- **WHEN** the popup for an `mxc://` reaction is shown in a GUI frame and its image finishes loading while the cursor is still on it
- **THEN** the popup is shown again with the image and with the same border as before

#### Scenario: Late image after moving away
- **WHEN** the cursor leaves an `mxc://` reaction before its image finishes loading
- **THEN** the popup stays hidden when the image arrives

#### Scenario: Image downloaded while the cursor stays
- **WHEN** the popup for an `mxc://` reaction is shown in a GUI frame, its image is not cached, and the download finishes while the cursor is still on the reaction in the selected window
- **THEN** the popup is shown again with the image

#### Scenario: Moving within one reaction
- **WHEN** a popup is shown for the reaction `👍 2` and the next command moves the cursor to another character of `👍 2`
- **THEN** the popup is neither hidden nor shown again

#### Scenario: Switching to another buffer
- **WHEN** a popup is shown for a reaction in a room buffer and the user selects a window showing a thread buffer, or any other buffer
- **THEN** the popup of the room buffer is hidden; in the thread buffer the popup for the reaction at its cursor, if any, is shown instead

### Requirement: Link URL at point
As soon as a command leaves the cursor on a link's visible text in a room or thread buffer, with no idle delay, the echo area SHALL show the link's URL, in GUI and terminal frames, without adding it to `*Messages*`. Moving the cursor onto another link SHALL show that link's URL. A spoiler SHALL show nothing. An `mxc://` emoticon SHALL keep its hover popup instead. The mouse tooltip on link text SHALL still show the URL.

#### Scenario: Cursor on a link
- **WHEN** the body is `see [docs](https://example.org)` and a command leaves the cursor on `docs`, in a GUI or a terminal frame
- **THEN** the echo area shows `https://example.org` at once, no popup frame is shown, and `*Messages*` does not gain the URL

#### Scenario: Cursor on a mention
- **WHEN** the cursor rests on the mention `Alice` of `[Alice](https://matrix.to/#/@alice:s)`
- **THEN** the echo area shows `https://matrix.to/#/@alice:s`

#### Scenario: Cursor on a spoiler
- **WHEN** the cursor rests on `Spoiler` of `[Spoiler](<the end>)`
- **THEN** nothing is shown and `the end` does not appear in the echo area

#### Scenario: Cursor on an emoticon
- **WHEN** the cursor rests on an `mxc://` emoticon link in a GUI frame
- **THEN** the emoticon popup is shown as before, not the `mxc://` URL

#### Scenario: Cursor off a link
- **WHEN** the cursor rests on plain body text
- **THEN** no URL is shown

#### Scenario: Mouse hover keeps the tooltip
- **WHEN** the mouse hovers over the link text `docs`
- **THEN** the tooltip (or the echo area, with `tooltip-mode` off) shows `https://example.org`

### Requirement: Inline emphasis in message bodies
In message bodies and reply quotes, `**x**` and `__x__` SHALL use `neoment-bold`, `*x*` and `_x_` SHALL use `neoment-italic`, and `~~x~~` SHALL use `neoment-strike`. A marker counts only when the text it opens is not whitespace and an `_` or `__` marker is not inside a word. Emphasis MUST NOT apply inside inline code, code blocks, or the URL part of a `[text](url)` link.

#### Scenario: Bold text
- **WHEN** Alice sends a message whose body is `say **this** now`
- **THEN** `this` has the face `neoment-bold` and `say ` and ` now` do not

#### Scenario: Italic forwarded notice
- **WHEN** a forwarded message is displayed
- **THEN** `↪️ Forwarded:` has the face `neoment-italic`

#### Scenario: Underscores inside a word
- **WHEN** the body is `snake_case_name`
- **THEN** no part of it has the face `neoment-italic`

#### Scenario: Lone asterisk
- **WHEN** the body is `2 * 3 * 4`
- **THEN** no part of it has the face `neoment-italic`

#### Scenario: Strikethrough
- **WHEN** the body is `~~old~~ new`
- **THEN** `old` has the face `neoment-strike`

### Requirement: Inline code in message bodies
Inline `` `x` `` SHALL use `neoment-code`, with no other markdown styling inside it.

#### Scenario: Inline code keeps asterisks
- **WHEN** the body is `` run `a**b**c` ``
- **THEN** `a**b**c` has the face `neoment-code` and none of it has the face `neoment-bold`

### Requirement: Code blocks in message bodies
Lines between an opening ```` ```[lang] ```` line and the next ```` ``` ```` line (or the end of the body) SHALL be highlighted like the major mode for `lang` when that mode is available, and SHALL use `neoment-code` otherwise. No markdown styling SHALL apply inside them. The language name on the opening fence SHALL use `neoment-markup`.

#### Scenario: Known language
- **WHEN** the body is ```` ```elisp ````, `(defun f () "doc")`, ```` ``` ```` on three lines
- **THEN** `defun` has the keyword face `emacs-lisp-mode` gives it and `"doc"` has a string face

#### Scenario: Unknown or missing language
- **WHEN** the body is ```` ``` ````, `a *b* c`, ```` ``` ```` on three lines
- **THEN** `a *b* c` has the face `neoment-code` and no part of it is italic

### Requirement: Headings in message bodies
A body line starting with `# `, `## ` or `### ` SHALL use `neoment-heading` for the whole line, marker included. The marker is never hidden.

#### Scenario: Second-level heading
- **WHEN** the body is `## Notes`
- **THEN** the line shows `## Notes` with the face `neoment-heading`

### Requirement: Links in message bodies
For a `[text](url)` link outside code, `text` SHALL be the visible part, `url` SHALL be shown as its tooltip, and `text` SHALL use `neoment-link` unless a mention or emoticon face applies. A spoiler `[Spoiler…](content)` SHALL show only `Spoiler…`, with no tooltip.

#### Scenario: Mention shows the name
- **WHEN** a message mentions `[Alice](https://matrix.to/#/@alice:s)` with the default settings
- **THEN** the buffer shows `Alice` in `neoment-mention` and no part of the URL is visible

#### Scenario: Mention with underscores
- **WHEN** the body is `[Foo](https://matrix.to/#/@foo_bar_baz:s)`
- **THEN** no part of the URL has the face `neoment-italic`

#### Scenario: Spoiler hidden
- **WHEN** the body is `[Spoiler](<the end>)` with the default settings
- **THEN** the buffer shows `Spoiler` and `the end` is not visible

#### Scenario: Plain link
- **WHEN** the body is `see [docs](https://example.org)`
- **THEN** the buffer shows `see docs`, `docs` in `neoment-link`, with the tooltip `https://example.org`

### Requirement: Hidden markup characters
When `neoment-room-hide-markup` is non-nil (the default), these SHALL be invisible in room and thread buffers: emphasis markers, inline-code backticks, fence backticks, and a link's `[`, `]` and `(url)`. When it is nil, they SHALL be visible in `neoment-markup`. Re-rendering the buffer (`g`) SHALL apply a changed value.

#### Scenario: Default display
- **WHEN** Alice sends `**this**` at 09:12:44 with the default settings
- **THEN** the margin shows `09:12:44               Alice ` and the text area shows `this` in bold

#### Scenario: Markup shown
- **WHEN** `neoment-room-hide-markup` is nil and the body is `**this**`
- **THEN** the line shows `**this**`, the asterisks in `neoment-markup` and `this` in bold

#### Scenario: Code fence display
- **WHEN** a code block opens with ```` ```elisp ```` with the default settings
- **THEN** the opening fence line shows only `elisp` and the closing fence line shows no text

### Requirement: Copy keeps markdown
Copying styled message text MUST include all markdown, hidden or not, so the copied text is the message's markdown.

#### Scenario: Copy a bold message
- **WHEN** the user copies the line showing a bold `this` sent as `**this**`
- **THEN** the kill ring receives `**this**`

#### Scenario: Copy a mention
- **WHEN** the user copies a line showing the mention `Alice`
- **THEN** the kill ring receives `[Alice](https://matrix.to/#/@alice:s)`

### Requirement: Margin follows text scale
When the text of a room or thread buffer is scaled, the left margin of every window that shows it SHALL be wide enough for 29 columns of the buffer's scaled default font, so the time and sender name still fit. Where glyph sizes do not change (terminal frames), the margin SHALL stay 29 columns.

#### Scenario: Text scaled up
- **WHEN** the user scales the room buffer's text by a factor of 1.2 (`C-x C-+`)
- **THEN** the left margin of every window showing it fits the 29-column time and name in the scaled font, with nothing clipped, and is back to 29 columns when the scale is reset

#### Scenario: Text scaled in a terminal
- **WHEN** the user presses `C-x C-+` in a room buffer in `emacs -nw`
- **THEN** the left margin stays 29 columns

### Requirement: Point after a message jump
Commands that move to a message (`n`, `p`, go to replied message) SHALL leave point on the first content character of its header line, past the margin anchor, so the next `C-f` moves the cursor.

#### Scenario: Move to the next message
- **WHEN** the user presses `n` and the next message is Alice's `hi`
- **THEN** point is on `h`, and `C-f` moves the cursor onto `i`

### Requirement: Gap after the bar
Every screen row of the text area, including soft-wrapped rows and image rows, SHALL start with a gap the width of one literal space (`" "`). The gap SHALL NOT be buffer text. In this spec, "column 0 of the text area" means the first column after that gap.

#### Scenario: Gap between bar and text
- **WHEN** Alice's `hi` is shown
- **THEN** a gap one space wide separates the bar (or, in a terminal, the margin) from `h`
- **AND** copying that line puts `hi` in the kill ring

#### Scenario: Gap on wrapped and image rows
- **WHEN** a soft-wrapped line and an inline image are shown
- **THEN** the wrapped row and the image row also start with the one-space gap

### Requirement: Fringe bar
In graphical frames, the left fringe of room and thread windows SHALL be 1 pixel wide and drawn in the `neoment-room-bar` face, forming a bar between the margin and the text area. By default the bar SHALL have the colour of the date separator line (`neoment-comment`). The right fringe SHALL be 0 pixels wide, since it would otherwise be drawn in the same face, and soft-wrapped rows SHALL NOT end in a `\` continuation glyph. In terminal frames there is no bar.

#### Scenario: Bar beside a wrapped line and an image
- **WHEN** a room buffer with a soft-wrapped line and an inline image is shown in a GUI window
- **THEN** the fringe bar is drawn on every screen row, including the wrapped part of the line and the full height of the image row

#### Scenario: Terminal frame
- **WHEN** a room buffer is shown in `emacs -nw`
- **THEN** no bar is shown, and the one-space gap follows the margin directly

### Requirement: Read receipt type
Automatic read marking (see Automatic read marking) SHALL send, in place of `m.read`, the receipt chosen by `neoment-read-receipt-type`: `m.read` for `public` (the default) and `m.read.private` for `private`. `m.fully_read` SHALL be sent as before.

#### Scenario: Public by default
- **WHEN** `neoment-read-receipt-type` is not customised and the user switches to the buffer of an unread room
- **THEN** the read markers request holds `m.read` and `m.fully_read`

#### Scenario: Private receipts
- **WHEN** `neoment-read-receipt-type` is `private` and the user switches to the buffer of an unread room
- **THEN** the read markers request holds `m.read.private` and `m.fully_read`, and no `m.read`

### Requirement: Read receipt line
When `neoment-show-read-receipts` is non-nil, a message SHALL be followed, after its reaction and thread lines, by one right-aligned line `Read by <names>` in the comment face, naming the members whose receipt is placed on it (see Read receipt placement), newest receipt first. The current user SHALL never be named. Past 3 names the line SHALL show the first 3 and end with ` +<n>`. The line is decoration and belongs to its message.

#### Scenario: Two readers
- **WHEN** Bob's main receipt (ts 2000) and Carol's (ts 1000) are on Alice's `hi`
- **THEN** a line `Read by Bob, Carol` follows `hi`

#### Scenario: Truncated
- **WHEN** five other members' receipts are on the same message
- **THEN** the line names three of them and ends with `+2`

#### Scenario: Own receipt left out
- **WHEN** only the current user's receipt is on a message
- **THEN** no receipt line follows it

#### Scenario: Reader moves on
- **WHEN** Bob's receipt is on `hi` and a sync moves it to the later `bye`
- **THEN** after the re-render, Bob is named under `bye` and no longer under `hi`

#### Scenario: Display turned off
- **WHEN** `neoment-show-read-receipts` is nil
- **THEN** no receipt line is shown, and receipts are still tracked

### Requirement: Read receipt placement
A receipt SHALL be placed on the shown message whose effective (original) id is its event. Otherwise, when the timestamp of its event is known (recorded with the receipt, loaded or pending), it SHALL be placed on the last shown message at or before that timestamp; for an edit event that is the edit's own timestamp, not that of the edited message. Otherwise, or when no shown message is that old, it SHALL not be shown, and SHALL be shown once its event is loaded.

#### Scenario: Receipt on a reaction
- **WHEN** Bob's receipt is on a loaded reaction sent after `hi` and before `bye`
- **THEN** Bob is named under `hi`

#### Scenario: Receipt on an edit
- **WHEN** `hi` (ts 1000) and `bye` (ts 2000) are shown, `hi` was edited by `$edit` sent at ts 3000, and Bob's receipt is on `$edit`
- **THEN** Bob is named under `bye`, not under `hi`

#### Scenario: Receipt on an event loaded later
- **WHEN** Bob's receipt is on an event not loaded yet, and older history holding that event is then loaded
- **THEN** Bob is named under that message, or under the nearest earlier shown message

### Requirement: Thread receipts in buffers
The room buffer SHALL only show main receipts. A thread buffer SHALL only show receipts whose thread is its root; an unthreaded receipt (no `thread_id`) SHALL be shown in the room buffer only, even when its event is a thread reply.

#### Scenario: Thread receipt not in the room buffer
- **WHEN** Bob's only receipt has `thread_id` `$root` on a thread reply
- **THEN** the room buffer shows no receipt line for Bob, and the `$root` thread buffer names Bob under that reply

### Requirement: Threaded receipts from thread buffers
When a thread buffer is entered, and after each update while it is visible and selected, the client SHALL send the receipt chosen by `neoment-read-receipt-type` for the newest reply of the thread with `POST /rooms/<r>/receipt/<type>/<event>` and body `{"thread_id": "<root>"}`, unless the current user's receipt for that thread is already on it. The room's read receipt, `fully_read` and unread state SHALL NOT change.

#### Scenario: Read a thread
- **WHEN** the user opens the thread `$root` whose newest reply is `$r2`, and their thread receipt is on `$r1`
- **THEN** `POST /rooms/<r>/receipt/m.read/$r2` is sent with `{"thread_id":"$root"}`

#### Scenario: Already read
- **WHEN** the thread buffer re-renders and the user's `$root` receipt is already on the newest reply
- **THEN** no receipt is sent

#### Scenario: Thread without replies
- **WHEN** the thread buffer shows only the root
- **THEN** no receipt is sent

### Requirement: Automatic thread receipts respect the user's marker
Pressing `m` on a reply in a thread buffer SHALL record an in-memory hold for that thread at the timestamp and event id of its newest reply. The automatic thread receipt SHALL NOT be sent while the newest reply's timestamp is lower than the hold's, or equal to it with the same event id; otherwise the hold SHALL be cleared and the receipt sent as usual. Only `m` SHALL create a hold. The newest reply SHALL be found with the thread root excluded by its id, whether or not the root is loaded.

#### Scenario: Receipt moved back with m
- **WHEN** the user pressed `m` on `$r1` in the `$root` thread buffer whose newest reply is `$r2`, and the server's echo of that receipt or another member's receipt re-renders the buffer
- **THEN** no receipt is sent, and once a reply `$r3` sent after `$r2` arrives, a receipt for `$r3` is sent

#### Scenario: Reply racing an automatic receipt
- **WHEN** the selected `$root` thread buffer automatically sent a receipt for `$r2`, and a reply `$r3`, whose timestamp is earlier than that receipt's `ts`, arrives in a later sync
- **THEN** a receipt for `$r3` is sent

#### Scenario: Thread root not loaded
- **WHEN** the `$root` thread buffer shows only the reply `$r1`, its root not being loaded
- **THEN** a receipt for `$r1` is sent

### Requirement: Bare URLs in message bodies
In message bodies and reply quotes of room and thread buffers, a bare URL starting with `http://` or `https://` SHALL be a link to itself. The whole URL SHALL stay visible, use `neoment-link`, and show the URL as its tooltip and in the echo area at point, as a markdown link does. A scheme counts only at the start of the body or after a character that is not a letter or digit. Other schemes and a URL with nothing after `//` SHALL NOT be linked.

#### Scenario: Plain URL
- **WHEN** the body is `see https://example.com now`
- **THEN** the buffer shows `see https://example.com now`, `https://example.com` in `neoment-link` with the tooltip `https://example.com`, and `see ` and ` now` are not links

#### Scenario: URL alone in a thread buffer
- **WHEN** a thread reply's body is `https://example.com/a?b=1&c=2#d`
- **THEN** the whole body is a link to `https://example.com/a?b=1&c=2#d` in the thread buffer

#### Scenario: Cursor on a bare URL
- **WHEN** the cursor rests on `https://example.com` of `see https://example.com now` for 0.5 s
- **THEN** the echo area shows `https://example.com`

#### Scenario: Scheme inside a word
- **WHEN** the body is `xhttps://example.com`
- **THEN** no part of it is a link

#### Scenario: Other schemes
- **WHEN** the body is `mail mailto:a@b.c or www.example.com`
- **THEN** no part of it is a link

### Requirement: Bare URL boundaries
A bare URL SHALL end before whitespace (including newlines and Unicode spaces, whatever the syntax table), `<`, `>`, `"` or a backtick. Trailing `.,;:!?'*_~` and closing quotes or full-width punctuation (`”’»›…。、，．！？：；`) SHALL NOT be part of it. A trailing `)`, `]` or `}` SHALL NOT be part of it when the URL has more of that closing character than of its opening one.

#### Scenario: URL followed by punctuation
- **WHEN** the body is `see https://example.com.`
- **THEN** the link is `https://example.com` and the final `.` is not a link

#### Scenario: URL in parentheses
- **WHEN** the body is `(https://example.com)`
- **THEN** the link is `https://example.com` and neither parenthesis is a link

#### Scenario: Balanced parentheses kept
- **WHEN** the body is `see https://en.wikipedia.org/wiki/Foo_(bar).`
- **THEN** the link is `https://en.wikipedia.org/wiki/Foo_(bar)`

#### Scenario: URL in typographic quotes
- **WHEN** the body is `“https://example.com”`
- **THEN** the link is `https://example.com` and neither quote is a link

#### Scenario: URL before a newline
- **WHEN** the body is `see https://x.com` followed by a newline and `next line`
- **THEN** the link is `https://x.com` and `next` is not a link

#### Scenario: URL in angle brackets
- **WHEN** the body is `<https://example.com>`
- **THEN** the link is `https://example.com` and the brackets are not links

### Requirement: Bare URLs left in code and links
A bare URL inside inline code, a code block, or the text or destination of a markdown link SHALL NOT be linked again. A markdown link whose text is its own URL, as converted from an HTML `<a>`, SHALL keep its single link to the destination.

#### Scenario: URL in inline code
- **WHEN** the body is ``run `curl https://example.com` now``
- **THEN** no part of it is a link and `curl https://example.com` has the face `neoment-code`

#### Scenario: URL in a code block
- **WHEN** the body is a fenced code block containing `https://example.com`
- **THEN** no part of the block is a link

#### Scenario: URL inside a markdown link
- **WHEN** the body is `[https://a.example](https://b.example)`
- **THEN** the buffer shows `https://a.example`, a single link to `https://b.example`, and `https://b.example` is not visible

#### Scenario: HTML link to itself
- **WHEN** the formatted body is `<a href="https://example.com">https://example.com</a>`
- **THEN** the buffer shows `https://example.com` once, as a link to `https://example.com`

### Requirement: No emphasis inside bare URLs
Emphasis markers inside a bare URL SHALL NOT style any part of it. Emphasis around a bare URL SHALL still apply.

#### Scenario: Underscores in a URL
- **WHEN** the body is `https://example.com/_a_/b`
- **THEN** no part of the URL has the face `neoment-italic` and the link is `https://example.com/_a_/b`

#### Scenario: Bold URL
- **WHEN** the body is `**https://example.com**`
- **THEN** the buffer shows `https://example.com` in `neoment-bold` and `neoment-link`, linked to `https://example.com`

### Requirement: Automatic read marking respects the user's marker
Pressing `m` in a room buffer SHALL record an in-memory, unpersisted hold at the timestamp and event id of the room's newest unread activity. Automatic read marking of the room buffer SHALL NOT send read markers while that activity's timestamp is lower than the hold's, or equal to it with the same event id; otherwise the hold SHALL be cleared and read markers sent as usual. Only `m` SHALL create a hold. Clearing the marked unread flag SHALL still happen while held.

#### Scenario: Marker moved back with m
- **WHEN** the room buffer showing `$1` and `$2` (from another user) is selected, the user presses `m` on `$1`, and the server's echo of that receipt or another member's receipt re-renders the buffer
- **THEN** no read markers request is sent after the one for `$1`, and the "New messages" marker stays after `$1`

#### Scenario: Newer message arrives
- **WHEN** the user pressed `m` on `$1` and then a message `$3` from another user, sent after `$2`, arrives while the buffer is selected
- **THEN** read markers are sent with `m.fully_read` and the configured receipt on the last activity, and the hold is cleared

#### Scenario: Newer message with the same timestamp
- **WHEN** the user pressed `m` on `$1` and then a message `$3` from another user, newer than `$2` but with the same `origin_server_ts`, arrives while the buffer is selected
- **THEN** read markers are sent for `$3` and the hold is cleared

#### Scenario: Thread reply after m
- **WHEN** the user pressed `m` on `$1` and then a thread reply from another user, sent after `$2`, arrives outside a limited timeline and re-renders the buffer
- **THEN** no read markers request is sent and the hold is kept

#### Scenario: Re-entering the buffer
- **WHEN** the user pressed `m` on `$1`, switched to another buffer, and switches back with no newer message from another user
- **THEN** no read markers request is sent

#### Scenario: Message racing an automatic receipt
- **WHEN** the selected room buffer was automatically marked read up to `$2`, and a message `$3` from another user, whose timestamp is earlier than that receipt's `ts`, arrives in a later sync
- **THEN** read markers are sent for `$3`

#### Scenario: No hold
- **WHEN** the room is unread and the user has not pressed `m` in it during this session
- **THEN** read markers are sent for the last activity as before

#### Scenario: Marked unread flag while held
- **WHEN** the user pressed `m` on `$1`, the room is then flagged as marked unread, and the user enters the room buffer with no newer message
- **THEN** the marked unread flag is cleared and no read markers request is sent

### Requirement: Explicit reads clear the room's marker hold
Marking the room as read with `r` in the room list, and successfully sending a plain message to the room timeline, SHALL clear the room's hold set by `m`. Sending a thread reply or an edit SHALL NOT clear it, and neither action SHALL clear a thread's hold.

#### Scenario: Explicit read clears the hold
- **WHEN** the user pressed `m` on `$1`, then marks the room read with `r` in the room list or sends a message to the room timeline
- **THEN** the hold is cleared

#### Scenario: Thread reply or edit keeps the hold
- **WHEN** the user pressed `m` on `$1`, then sends a thread reply or an edit in the room
- **THEN** the hold is kept

### Requirement: Custom reaction popup
For a reaction key that counts as an mxc URI, the hover popup's bold label (and the echo-area text without popup support) SHALL be the full shortcode with any leading and trailing `:` removed, then wrapped in `:`, or `Custom emoji` when there is no shortcode. The key SHALL NOT be shown. In GUI frames, an animated image in the popup SHALL play while the popup is shown and stop when it closes.

#### Scenario: Custom reaction title
- **WHEN** the cursor rests on a reaction with key `mxc://s/a` and shortcode `party`
- **THEN** the popup (or, in a terminal frame, the echo area) title is `:party:` and no part of `mxc://s/a` is shown

#### Scenario: Custom reaction without shortcode
- **WHEN** the cursor rests on a reaction with key `mxc://s/a` and no shortcode
- **THEN** the title is `Custom emoji`

#### Scenario: Animated image in the popup
- **WHEN** the cursor rests on a custom reaction whose image is an animated GIF, in a GUI frame
- **THEN** the popup image plays, and it stops playing once the cursor moves away and the popup closes

### Requirement: Custom reaction label
The label of a reaction key that counts as an mxc URI SHALL be its recorded shortcode with any leading and trailing `:` removed, then wrapped in `:`. A label longer than 24 characters SHALL be cut to 23 characters plus `…`, with the closing `:` lost. With no shortcode, the label SHALL be the `image` icon. The label text SHALL stay in the buffer when an image is drawn over it, so point, search and the reaction's text properties still work.

#### Scenario: Shortcode without colons
- **WHEN** the shortcode of `mxc://s/a` is `party`
- **THEN** the label is `:party:`

#### Scenario: Shortcode with colons
- **WHEN** the shortcode of `mxc://s/a` is `:party:`
- **THEN** the label is `:party:`

#### Scenario: Long shortcode
- **WHEN** the shortcode of `mxc://s/a` is `this_is_a_very_long_emote_name`
- **THEN** the label is the first 23 characters of `:this_is_a_very_long_emote_name:` followed by `…`

#### Scenario: No shortcode
- **WHEN** a reaction with key `mxc://s/a` has no recorded shortcode, with the default icons
- **THEN** the bubble shows the `image` icon, and with a count of 3 it reads `<image icon> 3`

#### Scenario: Search finds the label
- **WHEN** the bubble of `mxc://s/a` with shortcode `party` shows its image in a GUI frame and the user searches for `party`
- **THEN** the search stops on that bubble

### Requirement: Read-only notice
When the user cannot send `m.room.message` in a room that is not tombstoned, its room and thread buffers SHALL show an empty line and then `You do not have permission to post to this room` in the comment face, after the messages and before any typing line. The lines SHALL start at column 0 of the text area. The notice SHALL appear or disappear on the next render after the power levels change.

#### Scenario: Read-only room
- **WHEN** a room's power levels require 50 for `m.room.message` and the user's level is 0
- **THEN** the room buffer ends with an empty line and `You do not have permission to post to this room`, starting at column 0 of the text area

#### Scenario: Read-only thread buffer
- **WHEN** the room is read-only for the user and a thread buffer of it is rendered
- **THEN** the thread buffer ends with an empty line and `You do not have permission to post to this room`

#### Scenario: Read-only room with typing users
- **WHEN** the room is read-only for the user and Alice is typing
- **THEN** the notice is followed by the last line `Typing: Alice`

#### Scenario: Permission granted
- **WHEN** the room is read-only for the user and an `m.room.power_levels` event raises the user's level to 50
- **THEN** the re-rendered buffer has no read-only notice

#### Scenario: Tombstoned room
- **WHEN** a tombstoned room is read-only for the user
- **THEN** the buffer shows the tombstone lines and not the read-only notice

#### Scenario: Room that allows posting
- **WHEN** the user can send `m.room.message` in the room
- **THEN** no read-only notice is shown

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

### Requirement: Popup echo keeps command output
Echo-area text from a hover popup or a link URL SHALL NOT replace a message that the command which moved the cursor showed, and SHALL NOT be shown while the minibuffer is active. A posframe popup SHALL still be shown in those cases.

#### Scenario: Command shows a message
- **WHEN** a command moves the cursor onto the link `docs` and shows `Mark set` in the echo area
- **THEN** the echo area keeps `Mark set` and does not show the URL

#### Scenario: Minibuffer active
- **WHEN** the minibuffer is active and the cursor of the room buffer lands on a link
- **THEN** the URL is not shown in the echo area

#### Scenario: Posframe with a command message
- **WHEN** a command moves the cursor onto a 👍 reaction in a GUI frame and shows a message
- **THEN** the message stays in the echo area and the reaction popup is shown in its posframe

### Requirement: Attachment and thread bubble edges match the line
In GUI frames that can display SVG images, the left cap, content background and right cap of every attachment bubble, in a message or in a reply quote, and of the thread indicator SHALL cover the same rows, from the top to the bottom of the bubble's line. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The buffer text SHALL stay unchanged.

#### Scenario: Audio bubble in a GUI frame
- **WHEN** a message has an `m.audio` attachment and the room is shown in a GUI frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of the audio bubble have the same top and bottom as its content background, and the bubble text still reads `  Audio[: f] │ <dur> │ <size>` between the two edge characters

#### Scenario: Other attachment types
- **WHEN** a message has an image, file, video or location attachment in such a frame
- **THEN** the caps of its bubble also span the bubble's line

#### Scenario: Quoted attachment bubble
- **WHEN** Bob replies to Alice's audio message and the room is shown in such a frame
- **THEN** the caps of the quoted audio bubble on the `┃ ` line also span that line

#### Scenario: Thread indicator
- **WHEN** a message has thread replies and the room is shown in such a frame
- **THEN** the caps of the `↳ <n> replies` bubble span its line

#### Scenario: Bubble line keeps its height
- **WHEN** an attachment bubble holds only default-font text and icon glyphs
- **THEN** its line is no taller than a text line

#### Scenario: Text scale change
- **WHEN** the user scales the text of a room buffer that shows an attachment bubble in a GUI frame
- **THEN** the buffer is re-rendered once, the caps take the new line height, and point stays on the same message text

#### Scenario: Terminal or no SVG
- **WHEN** the room is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** attachment and thread bubbles use the edge characters as glyphs, as before, with no `display` property on them

### Requirement: Tombstone notice without replacement
A tombstone without a replacement room SHALL show only its body after the empty line, with no key binding on it.

#### Scenario: Tombstone without replacement
- **WHEN** the room is tombstoned with no replacement room
- **THEN** the buffer ends with an empty line and the tombstone body, and `RET` on the body runs `neoment-room-compose`

### Requirement: Tombstone notice key text follows the bindings
The key named in the tombstone notice SHALL be the current binding of `neoment-room-goto-replacement` in `neoment-room-mode-map`.

#### Scenario: Rebound key
- **GIVEN** the user bound `neoment-room-goto-replacement` to `C-c n` and unbound `]`
- **WHEN** a tombstoned room with a replacement renders
- **THEN** the last notice line reads `Press RET here or C-c n to go to the new room.`

### Requirement: Actionable tombstone notice
In a room or thread buffer, `RET` on any line of a tombstone notice that names a replacement room SHALL go to that room. In a preview, the notice lines SHALL have no key binding.

#### Scenario: RET on the notice
- **WHEN** the user presses `RET` on the `New room: !new:s` line of a room buffer
- **THEN** Neoment goes to `!new:s`

#### Scenario: RET at the end of the tombstone notice
- **GIVEN** a tombstoned room with replacement `!new:s` and no typing users, with the cursor at the end of the buffer
- **WHEN** the user presses `RET`
- **THEN** Neoment goes to `!new:s` and no compose buffer opens

#### Scenario: Notice in a preview
- **WHEN** a previewed room is tombstoned with replacement `!new:s`
- **THEN** the notice lines are shown, and `RET` on them does not join `!new:s`

### Requirement: Predecessor line
A room buffer of a room with a known predecessor SHALL start with `This room continues an older room. Press RET here or <key> to open it.` in the comment face, followed by an empty line, before the first date separator. `<key>` is the current key of `neoment-room-goto-predecessor` (`[` by default). `RET` on that line SHALL go to the predecessor room. The line SHALL be a decoration. Thread buffers and previews SHALL NOT show it.

#### Scenario: Room with a predecessor
- **GIVEN** `!new:s` has predecessor `!old:s` and one message
- **WHEN** its room buffer renders
- **THEN** line 1 is `This room continues an older room. Press RET here or [ to open it.`, line 2 is empty, and line 3 is the date separator of the message

#### Scenario: Room without a predecessor
- **WHEN** a room whose create event has no `predecessor` renders
- **THEN** line 1 is the date separator of its first message, as before

#### Scenario: Empty timeline
- **GIVEN** a room with a predecessor and no loaded messages
- **WHEN** its room buffer renders
- **THEN** the buffer starts with the predecessor line

#### Scenario: Thread buffer
- **WHEN** a thread buffer of a room with a predecessor renders
- **THEN** no predecessor line is shown

#### Scenario: Copy leaves the line out
- **WHEN** the user copies a region that includes the predecessor line
- **THEN** the copied text does not include it

### Requirement: No double empty line after the predecessor line
The empty line after the predecessor line SHALL be left out when the line after it would also be empty (an empty timeline followed by a tombstone or the read-only notice), or when nothing follows the predecessor line.

#### Scenario: Empty timeline of a tombstoned room
- **GIVEN** a room with a predecessor, a tombstone and no loaded messages
- **WHEN** its room buffer renders
- **THEN** the predecessor line is followed by a single empty line and then the tombstone body

#### Scenario: Nothing after the predecessor line
- **GIVEN** a room with a predecessor, no loaded messages, no tombstone and no typing users, where the user can post
- **WHEN** its room buffer renders
- **THEN** the buffer holds only the predecessor line

### Requirement: Re-render around the predecessor line
When a re-render adds or removes the predecessor line, a cursor or window start that is not on a message SHALL stay on the same line of the rest of the buffer, at the same column when the line is long enough.

#### Scenario: Predecessor learned after the first render
- **GIVEN** a tombstoned room buffer with no known predecessor and the cursor at the end of the buffer, on the tombstone notice
- **WHEN** the fetched `m.room.create` event names a predecessor and the buffer re-renders
- **THEN** the cursor is still at the end of the buffer, on the tombstone notice

### Requirement: Local echo position
Local echoes SHALL be shown after every received message, in the order in which they were first sent, whatever the local clock says. They SHALL NOT count as new messages for the unread marker, nor get read receipt lines.

#### Scenario: Two quick messages
- **WHEN** the user sends `one` and then `two`, and the server confirms `two` first
- **THEN** `one` stays above `two` until an event replaces one of them, and each echo is replaced by its own event

#### Scenario: Message received meanwhile
- **WHEN** a message from Bob arrives while `hello` is being sent
- **THEN** Bob's message is shown above `hello`

#### Scenario: Room without loaded messages
- **WHEN** the user sends the first message of an empty room
- **THEN** its echo is shown under its date

### Requirement: Local echo appearance
An echo SHALL look like the final message, except that while it is being sent it is dimmed and ends with ` (sending...)`, and that after a failure it is followed by a line `Not sent: <reason>. Press y to send again or k to discard.` in an error face, naming the current keys of those commands. A period that ends the reason SHALL NOT be doubled. Once the server confirms it, it SHALL have no mark.

#### Scenario: State without color
- **WHEN** the user looks at a message being sent and at a failed one in a terminal without colors
- **THEN** the texts `(sending...)` and `Not sent:` tell them apart

#### Scenario: Confirmed before sync
- **WHEN** the server confirms a message and its event has not arrived yet
- **THEN** the message is shown as a normal message

#### Scenario: Rebound key
- **WHEN** the user binds the send again command to `Y` instead of `y`, and a message fails
- **THEN** its line says `Press Y to send again`

### Requirement: Local echo of a thread message
The echo of a thread message SHALL be shown in the thread's buffer. While that thread has no buffer, it SHALL be shown in the room buffer instead, followed by ` (in thread)`.

#### Scenario: Thread buffer open
- **WHEN** the user sends a message from a thread buffer
- **THEN** its echo is shown in the thread buffer and not in the room buffer

#### Scenario: New thread
- **WHEN** the user starts a thread with `t` from the room buffer and the send fails
- **THEN** the failed message is shown in the room buffer with ` (in thread)`, and `y` sends it to the thread

#### Scenario: Thread buffer closed
- **WHEN** the user closes the thread buffer that shows a failed message
- **THEN** the failed message is shown in the room buffer

### Requirement: Cursor when an echo is replaced
When the event of a local echo replaces it, the cursor and the window start SHALL stay where they are; a cursor or window start on the echo SHALL be on the same offset of the final message. A cursor at the end of the buffer, after an echo, SHALL stay at the end of that echo, or of its final message, when other messages are added.

#### Scenario: Cursor on the echo
- **WHEN** the cursor is on the third character of an echo, Bob's message was received after it was sent, and its event arrives
- **THEN** the cursor is on the third character of the final message

#### Scenario: Cursor on an older message
- **WHEN** the cursor is on an older message and an echo is added, fails or is replaced
- **THEN** the cursor and the window start do not change

#### Scenario: Cursor at the end of the buffer
- **WHEN** the cursor is at the end of the buffer, after the last of two failed messages, and a message from Bob arrives
- **THEN** Bob's message is shown above both, and the cursor is still at the end of the last failed message

### Requirement: Cursor when an echo leaves the buffer
When an echo is no longer shown in the buffer and nothing there replaces it, because it was discarded, its thread's buffer was opened, or its event is shown only in the thread, the cursor and window start SHALL stay on the same line and column, or the nearest ones that exist, and the window SHALL NOT become blank.

#### Scenario: Thread message replaced in the room buffer
- **WHEN** the cursor and the window start are on an echo marked ` (in thread)` in the room buffer, and its event arrives
- **THEN** both stay on the line where the echo was

#### Scenario: Last message discarded
- **WHEN** the window starts on a failed message at the end of the timeline and the user discards it
- **THEN** the window shows the last remaining line and the cursor is on it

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

### Requirement: Jump to date
`j` in a room buffer, and `j` "Jump to date" in the "Navigate" group of the room menu, SHALL read a date as in "Jump to date input" and show `Looking up <date>...`, `<date>` being `YYYY-MM-DD`. It SHALL then `GET /_matrix/client/v1/rooms/<r>/timestamp_to_event` with `dir=f` and `ts` the milliseconds of midnight starting that day, in the time zone messages are shown in.

#### Scenario: Request
- **GIVEN** messages are shown in UTC
- **WHEN** the user presses `j` in the room `!r:s` and enters `2026-11-03`
- **THEN** a `GET /_matrix/client/v1/rooms/%21r%3As/timestamp_to_event` is sent with `ts=1793664000000` and `dir=f`

#### Scenario: Menu entry
- **WHEN** the user opens the room menu
- **THEN** its "Navigate" group has `j` "Jump to date"

### Requirement: Jump to date input
The date SHALL be typed, relative such as `-2w` or `-mon`, or picked in a calendar driven from the keyboard. A date typed without a year SHALL be this year's. Any time in it SHALL be ignored.

#### Scenario: Time ignored
- **WHEN** the user enters `2026-11-03 15:30`
- **THEN** the request has the `ts` of midnight starting 3 November 2026

#### Scenario: Date without a year
- **WHEN** today is 24 December 2026 and the user enters `11-03`
- **THEN** a request is sent with the `ts` of midnight starting 3 November 2026 and nothing is refused

### Requirement: Jump to a future date
A date after today SHALL be refused with `That date is in the future`, sending no request and leaving point where it was. Today SHALL be accepted.

#### Scenario: Future date
- **WHEN** today is 24 December 2026 and the user enters `2026-12-25`
- **THEN** `That date is in the future` is shown and no request is sent

### Requirement: Jump to date fallback
When the `dir=f` request fails with `M_NOT_FOUND`, the client SHALL send the same request once with `dir=b` and, when it succeeds, show `No messages after <date>; showing the latest before it` after moving. When that one fails with `M_NOT_FOUND` too, it SHALL show `No messages found near <date>` and leave point where it was.

#### Scenario: Date after the last message
- **WHEN** the `dir=f` request fails with `M_NOT_FOUND` and the `dir=b` request returns `$last`
- **THEN** point moves to `$last` and `No messages after <date>; showing the latest before it` is shown

#### Scenario: No message in either direction
- **WHEN** both requests fail with `M_NOT_FOUND`
- **THEN** `No messages found near <date>` is shown, no third request is sent and point does not move

### Requirement: Moving to the found event
Before moving, the client SHALL set the mark as in "Jump to date mark". When the found event is already loaded, point SHALL move to it without another request, as in "Point after a message jump". The client SHALL then show `Jumped to <date>`, or `Jumped to <date> (first message on YYYY-MM-DD HH:MM)` when the message point moved to is on another day than the date entered, the time being that message's.

#### Scenario: Event already loaded
- **WHEN** the returned event `$e` is loaded and shown
- **THEN** no history request is sent, point is on the first content character of the header line of `$e`, the mark is where point was, and `Jumped to <date>` is shown

#### Scenario: First message after a quiet weekend
- **WHEN** the user enters `2026-11-07` and the returned event is from 9 November 2026 at 08:15
- **THEN** `Jumped to 2026-11-07 (first message on 2026-11-09 08:15)` is shown

#### Scenario: Time of the message reached
- **WHEN** the user enters `2026-11-07`, the returned event is a reaction from 9 November 2026 at 07:00 and the next shown message is from 08:15
- **THEN** `Jumped to 2026-11-07 (first message on 2026-11-09 08:15)` is shown

### Requirement: Jump to date mark
The mark SHALL be set where point was in the room buffer when the jump started, on the same message text even when the user moved point while waiting, so `C-u C-SPC` returns there. When the jump shows a window, that message is not shown: the mark SHALL be set on it when the user returns to the live timeline.

#### Scenario: Point moved while loading
- **WHEN** the found event is loaded and shown and the user moves point before the `timestamp_to_event` answer arrives
- **THEN** after the move the mark is where point was when `j` was pressed

#### Scenario: Back from a window
- **WHEN** the jump showed a window and the user presses `.`
- **THEN** `C-u C-SPC` moves to the message point was on when `j` was pressed

### Requirement: Found event not shown
When the found event is not a message the room buffer shows (a reaction, a redaction, a thread reply, a hidden state event, or an event history did not bring), or is a state notice, point SHALL move to the first shown message whose time is at or after the event's time, or, when there is none, to the last shown message, as chosen in "Jump to date skips state notices". The jump SHALL NOT fail for this reason.

#### Scenario: Reaction returned
- **WHEN** the returned event is a reaction at 10:00, and the shown messages around it are at 09:58 and 10:03
- **THEN** point is on the message of 10:03

#### Scenario: Thread reply returned
- **WHEN** the returned event is a thread reply newer than every shown message
- **THEN** point is on the last shown message

### Requirement: Jump to date skips state notices
When choosing where point goes, a jump to date SHALL never choose a state notice, as `n` and `p` skip them. When only state notices are shown, `No messages found near <date>` SHALL be shown and point SHALL not move.

#### Scenario: State notice skipped
- **WHEN** the returned event is a reaction at 10:00, a state notice is shown at 10:01 and a message at 10:03
- **THEN** point is on the message of 10:03

### Requirement: Jump to date from a thread buffer
In a thread buffer, `j` SHALL run the jump in the room buffer of the same room, selecting it (and opening it when it is not open), since the request does not know threads.

#### Scenario: Thread buffer
- **WHEN** the user presses `j` in a thread buffer of `!r:s` and enters a date
- **THEN** the room buffer of `!r:s` is selected and point moves there

### Requirement: Jump to date errors
A failure with `M_UNRECOGNIZED`, or a 404 or 405 without the `M_NOT_FOUND` errcode, SHALL show `This server does not support jumping to a date`. Any other failure, including `M_FORBIDDEN` for history the user cannot see, SHALL show `Error jumping to date: <e>`. After an error no further request SHALL be sent and point SHALL not move.

#### Scenario: Server without the endpoint
- **WHEN** the request fails with status 404 and errcode `M_UNRECOGNIZED`
- **THEN** `This server does not support jumping to a date` is shown and no `dir=b` request is sent

#### Scenario: History not visible
- **WHEN** the request fails with `M_FORBIDDEN`
- **THEN** `Error jumping to date: ` and the error are shown and no other request is sent

### Requirement: Call marker in the header line
While the room has an active call (see matrix-events "Call member state"), the header line of its room and thread buffers SHALL show ` [call in progress]` right after the room name. In a room buffer it comes before ` - <topic>`. In a thread buffer it comes after `🧵 Thread in <name>`. When no call is active, the header line is as "Room buffer display" describes.

#### Scenario: Header with an active call
- **WHEN** the room "dev" has topic "Daily chat" and an active call
- **THEN** the header line shows `dev [call in progress] - Daily chat`

#### Scenario: Header without a topic
- **WHEN** the room "dev" has no topic and an active call
- **THEN** the header line shows `dev [call in progress]`

#### Scenario: Thread header with an active call
- **WHEN** a thread buffer of the room "dev" is shown while the room has an active call
- **THEN** the header line shows `🧵 Thread in dev [call in progress]`

#### Scenario: Call ends
- **WHEN** the only call member of "dev" leaves
- **THEN** the header line shows `dev - Daily chat` again

### Requirement: Reopening a room next to its thread buffer
When a thread buffer keeps a room tracked, opening its room buffer SHALL keep the room's messages, raw events, gaps, thread history and history token. With a token or `End`, the buffer SHALL show the kept messages at once, point at the newest, and SHALL NOT load a first history page. With no token, that page SHALL be loaded from the sync token and merged with the kept messages.

#### Scenario: Reopen the room while its thread buffer is open
- **WHEN** the room buffer was killed while a thread buffer of the same room stayed open, and the user opens the room again
- **THEN** the new room buffer shows the messages the room had loaded, newest last, with point at the end, no history page is requested, and the thread buffer still shows the thread root and its replies

#### Scenario: Messages that arrived while only the thread buffer was open
- **WHEN** the room buffer was killed while a thread buffer of the same room stayed open, a sync then delivered new messages of the room, and the user opens the room again
- **THEN** the new room buffer shows those new messages after the ones loaded before

#### Scenario: Reopen after the whole history was loaded
- **WHEN** the room's whole history was loaded (`prev_batch` is `End`), the room buffer was killed while a thread buffer stayed open, and the user opens the room again
- **THEN** the new room buffer shows the whole history, and loading more says `No more messages to load`

#### Scenario: Older history after reopening
- **WHEN** the room buffer was reopened next to its thread buffer and the user loads more history
- **THEN** the request continues from the history token kept from before, and the older messages are added before the kept ones

#### Scenario: Gap recorded while only the thread buffer was open
- **WHEN** a limited sync recorded a gap in the room while only a thread buffer of it was open, and the user opens the room again
- **THEN** the room buffer shows the gap's messages once loaded, or its missing messages line at its place while they are not

#### Scenario: Thread history keeps working after reopening
- **WHEN** the room buffer was reopened next to an open thread buffer, and the user loads more replies in that thread buffer or opens the thread again
- **THEN** the thread's loaded replies are still shown, its next page continues from where it stopped, and the new replies are shown

#### Scenario: Open the room of a thread opened on its own
- **WHEN** a thread buffer was opened while the room had no room buffer and no history loaded, and the user opens the room
- **THEN** the room's first history page is loaded from the sync token, the room buffer shows it together with the messages the room received meanwhile, and the thread buffer still shows the thread root and its replies

### Requirement: Go to an event
Going to an event of a joined room SHALL select its room buffer, opening it when needed and waiting for its first history page as a jump to a pinned message does. When the buffer shows the event, point SHALL move to it with no request. Otherwise the client SHALL load the timeline window around the event and show it in the room buffer with point on the event. A window that arrives after the user went to another event, returned to the live timeline or sent a message from the room SHALL be ignored.

#### Scenario: Late window after returning to live
- **WHEN** the user goes to `$old`, presses `.` before its window arrives, and the window then arrives
- **THEN** the room buffer still shows the live timeline

#### Scenario: Event shown
- **WHEN** the room buffer shows `$e` and the user goes to `$e`
- **THEN** no request is sent, point is on the first content character of the header line of `$e`, and the mark is where point was

#### Scenario: Event not loaded
- **WHEN** the user goes to `$old`, which the room has not loaded
- **THEN** one `GET /_matrix/client/v3/rooms/<r>/context/%24old` is sent, and point is on `$old` in the room buffer once it arrives

#### Scenario: From a thread buffer
- **WHEN** the user goes to a main-timeline event from a thread buffer
- **THEN** the room buffer of the same room is selected and point moves there

### Requirement: Context request
The window request SHALL be `GET /rooms/<r>/context/<event>` with `limit=20` and `filter={"lazy_load_members":true}`. Its `events_before` (newest first), `event` and `events_after` SHALL be applied in timeline order as history, after its `state` applied as a state block, so that last activity, unread counts and the current room state do not change.

#### Scenario: Window order
- **WHEN** the response has `events_before` `[$b2, $b1]`, `event` `$e` and `events_after` `[$a1]`
- **THEN** the room buffer shows `$b1`, `$b2`, `$e`, `$a1` in that order

#### Scenario: Old state ignored
- **WHEN** the window's `state` has an `m.room.name` of `Old name` while the room is now named `New name`
- **THEN** the header line still says `New name`, and a member name from that `state` names the sender of a window message that has no newer name

#### Scenario: No unread change
- **WHEN** a window is loaded in a room that has no unread messages
- **THEN** the room stays read and its last activity does not change

### Requirement: Detached view
While the room buffer shows a window loaded around an event that does not reach the live end, the buffer SHALL show only the messages of that window, as one contiguous run. Messages received by sync meanwhile SHALL NOT be shown there. Thread buffers SHALL show their whole thread whatever the room buffer shows.

#### Scenario: Live messages hidden
- **WHEN** the room buffer shows a window from last month and a new message arrives by sync
- **THEN** the room buffer does not show the new message and point does not move

#### Scenario: Thread buffer unchanged
- **WHEN** a thread buffer of the room is open and the room buffer switches to a window
- **THEN** the thread buffer still shows its root and replies

### Requirement: Detached view header
While detached, the header line of the room buffer SHALL end with ` [older messages; <key> for the latest]`, `<key>` being the current binding of `neoment-room-goto-live` in `neoment-room-mode-map`.

#### Scenario: Default key
- **WHEN** the room buffer of `dev` shows a window
- **THEN** its header line reads `dev [older messages; . for the latest]`, with the topic in between when the room has one

#### Scenario: Rebound key
- **GIVEN** the user bound `neoment-room-goto-live` to `C-c l` and unbound `.`
- **WHEN** the room buffer shows a window
- **THEN** the header line names `C-c l`

### Requirement: Newer messages line
The last line of a detached view SHALL be `Newer messages are not shown. Press RET here or <newer> to load them, or <live> for the latest.`, the keys being the current bindings of `neoment-room-load-newer` and `neoment-room-goto-live`. `RET` on it SHALL load newer messages. It SHALL NOT be copied with messages nor count as a message.

#### Scenario: RET on the line
- **WHEN** point is on the newer messages line and the user presses `RET`
- **THEN** the next newer page of the window is loaded, as with `>`

#### Scenario: Not in the live view
- **WHEN** the room buffer shows the live timeline
- **THEN** no newer messages line is shown

### Requirement: Tail lines in a detached view
A detached view SHALL NOT show the typing line, local echoes or missing messages lines. The tombstone, predecessor, read-only and cannot-post notices SHALL be shown as in the live view, the predecessor line only when the window reaches the start of the room.

#### Scenario: Typing hidden
- **WHEN** someone types in the room while the room buffer shows a window
- **THEN** no typing line is shown, and it is shown again after returning to the live timeline

#### Scenario: Window at the room's start
- **WHEN** a window of an upgraded room is paged back to the room's first event
- **THEN** the predecessor line is shown above it

### Requirement: Forward pagination
Loading newer messages in a detached view SHALL `GET /rooms/<r>/messages?dir=f&limit=20&from=<the window's forward token>` and add the page below the window, as history. A present `end` SHALL become the forward token. An empty chunk with an `end` other than the token sent SHALL fetch the next page automatically. Messages: `Loading newer messages...`, then `Messages loaded` or `Error loading newer messages: <e>`.

#### Scenario: One page newer
- **WHEN** the user presses `>` in a detached view and the response has 20 events and an `end`
- **THEN** the 20 messages are shown below the window, point does not move, and the next `>` sends `from=<end>`

#### Scenario: Page fails
- **WHEN** the forward request fails with `M_LIMIT_EXCEEDED`
- **THEN** `Error loading newer messages: ` and the error are shown and the window does not change

#### Scenario: Already loading
- **WHEN** the user presses `>` again before the previous forward page arrives
- **THEN** `Already loading` is shown and no second request is sent

### Requirement: Joining the live timeline
A window SHALL join the live timeline when a page of the window brings an event the live timeline holds, when a forward page has no `end` (or an empty chunk whose `end` is the token sent), or when sync, a missing messages page or a live history page brings an event of the window. The room buffer SHALL then show the live timeline, with point and window start on the same text.

#### Scenario: Forward page reaches the live end
- **WHEN** point is on `$m` in a detached view and a forward page arrives without `end`
- **THEN** the buffer shows the live timeline, including the newest messages, the header line no longer mentions older messages, and point is still on `$m`

#### Scenario: Window loaded next to live messages
- **WHEN** the window around `$e` contains `$x`, which the live timeline already holds
- **THEN** the room buffer shows the live timeline with point on `$e`, and no newer messages line is shown

#### Scenario: Missing messages page reaches the window
- **WHEN** a missing messages page of a gap brings an event of the window
- **THEN** the room buffer shows the live timeline, point on the same message, and the gap's line stays above the oldest message loaded after the gap

### Requirement: Return to the live timeline
Returning to the live timeline SHALL show it in the room buffer with point at the end, set the mark on the message point was on when the window was opened when that message is shown, and drop the window. In the live view it SHALL only move point to the end.

#### Scenario: Return after a jump
- **WHEN** the user went from reply `$r` to its unloaded parent with `R`, then presses `.`
- **THEN** the buffer shows the newest messages with point at the end, and `C-u C-SPC` moves to `$r`

#### Scenario: Already live
- **WHEN** the user presses `.` in the live view
- **THEN** point moves to the end of the buffer and nothing is requested

### Requirement: Dropping a window
When a window is dropped (return to live, a jump to another window, room buffer killed, room untracked or client reset), the messages only the window holds SHALL be forgotten, so the room's memory does not grow and loading them again shows them again. A message of an open thread buffer SHALL stay, shown only there, with the window's reactions and edits of it, which SHALL NOT count as live. Reply quotes of shown messages SHALL keep their text.

#### Scenario: Window forgotten
- **WHEN** the user returns to the live timeline from a window around `$old`
- **THEN** the room no longer holds `$old`, and going to `$old` again sends a new context request and shows it

#### Scenario: Message also live
- **WHEN** a dropped window contained `$x`, which the live timeline also holds
- **THEN** `$x` is still shown in the live view

#### Scenario: Reaction on a thread root that stays
- **WHEN** a window holds the root `$root` of an open thread buffer and a reaction `$rx` on it, the window is dropped, and a window around `$w9` holding `$rx` and `$root` is loaded
- **THEN** the room buffer shows the window around `$w9`, not the live timeline

#### Scenario: Reaction kept for later
- **WHEN** a reaction received by sync targets `$old` of a window, the window is dropped, and `$old` is loaded again
- **THEN** `$old` shows the reaction again

#### Scenario: Second jump
- **WHEN** the room buffer shows a window around `$a` and the user goes to the unloaded `$b`
- **THEN** the window of `$a` is dropped and the buffer shows the window of `$b`

### Requirement: No automatic read marking in a detached view
While the room buffer shows a window, entering the buffer and updates while it is visible SHALL NOT send read markers nor clear the marked unread flag. `m` SHALL still set the read marker on the message at point. Thread buffers SHALL keep their threaded read receipts.

#### Scenario: Enter an unread room in a window
- **WHEN** a new message arrives by sync while the user reads a window of the room
- **THEN** no read markers are sent and the room stays unread in the room list

#### Scenario: Back to live
- **WHEN** the user returns to the live timeline in the selected window
- **THEN** read markers are sent as in "Automatic read marking"

### Requirement: Unread marker and receipts in a detached view
In a detached view, the unread marker SHALL be shown only when the fully read event is in the window, and a read receipt line only when its event is in the window.

#### Scenario: Receipt newer than the window
- **WHEN** Bob's read receipt is on a message newer than the window
- **THEN** the detached view shows no receipt line for Bob

#### Scenario: Marker inside the window
- **WHEN** the fully read event is in the window and followed by window messages
- **THEN** the unread marker is right after it

### Requirement: Sending from a detached view
Composing from a detached view SHALL send to the room as usual. When a message that is not in a thread is sent, the room buffer SHALL return to the live timeline with point at the end, where its local echo is shown. A sticker that is not in a thread SHALL return there too when it is sent, and shows once sync delivers it. Edits, reactions, redactions and thread messages SHALL NOT change the view.

#### Scenario: Message sent
- **WHEN** the user composes a message with `RET` in a detached view and sends it
- **THEN** the room buffer shows the live timeline with the echo at the end and point after it

#### Scenario: Sticker sent
- **WHEN** the user sends a sticker that is not in a thread from a detached view
- **THEN** the room buffer shows the live timeline with point at the end

#### Scenario: Reaction
- **WHEN** the user reacts to a window message
- **THEN** the buffer still shows the window

### Requirement: Event in a thread
When the event to go to is a thread reply, known or only learned from the window response, its thread buffer SHALL open with point on it, as for a pinned thread reply, and the room buffer SHALL keep its view.

#### Scenario: Reply learned from the window
- **WHEN** the user goes to the unloaded `$t` and the context response shows `$t` is a reply in thread `$root`
- **THEN** the thread buffer of `$root` opens with point on `$t` and the room buffer does not switch to the window

### Requirement: Event not shown in the window
When the event is not a message the window shows (a reaction, a redaction or a hidden state event), point SHALL move as in "Found event not shown", within the window. A redacted message or a state notice SHALL be gone to like any other message.

#### Scenario: Reaction
- **WHEN** the user goes to a reaction at 10:00, and the window messages around it are at 09:58 and 10:03
- **THEN** point is on the message of 10:03

### Requirement: Event not found
When the context request fails with `M_NOT_FOUND` or `M_FORBIDDEN`, the client SHALL show `The message could not be found or you cannot see it`. Any other failure SHALL show `Error loading the message: <e>`. After a failure the room buffer, its view and point SHALL not change.

#### Scenario: Event not visible
- **WHEN** the context request fails with status 404 and `M_NOT_FOUND`
- **THEN** `The message could not be found or you cannot see it` is shown and the buffer still shows what it showed

#### Scenario: Room buffer killed meanwhile
- **WHEN** the room buffer is killed before the context response arrives
- **THEN** nothing is shown and the room holds none of its events

### Requirement: Fetching the window of the found event
A jump to date whose found event is not shown SHALL reach it with a context request, as in "Go to an event", and then place point as in "Moving to the found event". A failed context request SHALL show `Error jumping to date: <e>` and leave point where it was. When the room buffer is killed meanwhile, including while the `timestamp_to_event` answer is pending, nothing more SHALL happen.

#### Scenario: Older event
- **WHEN** the returned event is older than every loaded message
- **THEN** exactly one context request and no history request is sent, and point moves to the event in the window

#### Scenario: Buffer killed during the lookup
- **WHEN** the room buffer is killed before the `timestamp_to_event` answer arrives
- **THEN** no error and no message are shown and no further request is sent

#### Scenario: Context fails
- **WHEN** the context request fails with `M_LIMIT_EXCEEDED`
- **THEN** `Error jumping to date: ` and the error are shown and point does not move

### Requirement: Poll question line
A message with poll data SHALL render its header line with the `poll` icon and a space before the question. The `poll` icon SHALL have a Nerd Font default and a plain fallback like the other icons. The question is rendered as message body text.

#### Scenario: Question line
- **WHEN** a room has the poll `Lunch?` from Bob
- **THEN** its first line shows Bob's header followed by the poll icon and `Lunch?`

#### Scenario: Plain icons
- **WHEN** `neoment-icons` is `neoment-plain-icons`
- **THEN** the poll icon is the plain poll icon

### Requirement: Poll answer lines
After the question, the poll SHALL show one line per answer, in poll order, indented two spaces: a marker, a space and the answer text. The marker is `( )`/`(•)` for a single-choice poll and `[ ]`/`[x]` for a multiple-choice poll, filled for the answers of the user's own counted selection, which also get the selected face.

#### Scenario: Single choice, own vote
- **WHEN** the user's counted vote on a single-choice poll is `b` "Sushi"
- **THEN** the answer lines read `  ( ) Pizza` and `  (•) Sushi`, and `Sushi` has the selected face

#### Scenario: Multiple choice
- **WHEN** a poll allows 2 selections and the user voted for `a`
- **THEN** the answer lines start with `  [x] ` for `a` and `  [ ] ` for the others

### Requirement: Poll results on answer lines
While results are visible (disclosed poll, or any closed poll), each answer line SHALL end with a bar of 10 cells (`█` for the share of voters rounded half up, `░` for the rest), its count and its percentage of voters, with answer texts padded to the same width. These parts are decorations. Winning answers of a closed poll SHALL get the winner face.

#### Scenario: Disclosed results
- **WHEN** a disclosed open poll has 4 voters, 3 for `a` "Pizza" and 1 for `b` "Sushi"
- **THEN** the `Pizza` line ends with `████████░░ 3 (75%)` and the `Sushi` line with `███░░░░░░░ 1 (25%)`

#### Scenario: Undisclosed open poll
- **WHEN** an undisclosed poll is open
- **THEN** its answer lines show no bar, count or percentage

#### Scenario: Winner highlighted
- **WHEN** a closed poll's winner is `a`
- **THEN** the `a` answer text has the winner face and the other answers do not

### Requirement: Poll status line
After the answers, a status line in the status face SHALL show `<n> vote(s)` (`1 vote`, `2 votes`). An open undisclosed poll adds ` · Results when the poll ends`. A closed poll starts with `Ended · ` and adds ` · Final results`. The line is a decoration. Reactions and the thread indicator follow it.

#### Scenario: Open disclosed poll
- **WHEN** a disclosed open poll has 2 voters and its relations are loaded
- **THEN** the status line reads `2 votes`

#### Scenario: Open undisclosed poll
- **WHEN** an undisclosed open poll has 1 voter and its relations are loaded
- **THEN** the status line reads `1 vote · Results when the poll ends`

#### Scenario: Closed poll
- **WHEN** a closed poll has 5 voters and its relations are loaded
- **THEN** the status line reads `Ended · 5 votes · Final results`

### Requirement: Incomplete poll results notice
While a poll's relations are not loaded yet, or the load stopped at the page cap, its status line SHALL add ` · Results may be incomplete`. After a failed load it SHALL add ` · Could not load all votes`. A poll in a buffer that loads no relations (preview, search) shows neither notice.

#### Scenario: Loading
- **WHEN** a poll is rendered while its relations are loading
- **THEN** its status line ends with ` · Results may be incomplete`

#### Scenario: Failed load
- **WHEN** the relations load of a poll failed
- **THEN** its status line ends with ` · Could not load all votes` and shows the votes recorded so far

### Requirement: Poll answer keymap
Each answer line's text SHALL carry `neoment-poll-answer`, the answer id, and the keymap `neoment-room-poll-answer-map` (front-sticky, rear-nonsticky, as on reaction bubbles), whose `RET` runs the vote command on that answer. Read-only renders SHALL add no keymap. `RET` elsewhere keeps its usual binding.

#### Scenario: RET on an answer
- **WHEN** point is at the start of the `Sushi` answer line of an open poll and the user presses `RET`
- **THEN** the vote command runs for `b` and no compose buffer opens

#### Scenario: RET on the question
- **WHEN** point is on the poll's question line and the user presses `RET`
- **THEN** the compose buffer opens as for any message

#### Scenario: Read-only render
- **WHEN** a poll is rendered in a room preview buffer
- **THEN** its answer lines have no keymap

### Requirement: Poll lines belong to the poll message
Every poll line SHALL carry the poll message's id, so message actions and message navigation on any poll line act on the poll. Link previews SHALL be looked up only from the question, not from answer texts.

#### Scenario: React from an answer line
- **WHEN** point is on an answer line and the user presses `a` and picks 👍
- **THEN** the reaction is sent for the poll message

### Requirement: Point stays on a poll answer line
When the buffer re-renders, point on a poll answer line SHALL stay on the line of the same answer, at the same column (limited to the line's end), even when answer lines change length.

#### Scenario: Count gains a digit
- **WHEN** point is on the `Sushi` line of a disclosed poll and `Pizza` goes from 9 to 10 votes
- **THEN** point stays at the same column of the `Sushi` line

#### Scenario: Undisclosed poll ends
- **WHEN** point is on the `Tacos` line of an undisclosed poll and the poll ends, so the answer lines gain padding and bars
- **THEN** point stays at the same column of the `Tacos` line

### Requirement: Placeholder face
The text of a placeholder SHALL be shown in the face `neoment-undecryptable`, in the timeline, in thread buffers and in reply quotes. Its time and sender SHALL look like those of any message. Once decrypted, the message SHALL be shown in the usual faces.

#### Scenario: Placeholder in the timeline
- **WHEN** a room shows an encrypted message from Bob
- **THEN** the margin shows its time and Bob's name, and the placeholder text has the face `neoment-undecryptable`

#### Scenario: Decrypted
- **WHEN** Bob's message is decrypted to `**hi**`
- **THEN** it is shown as the same message is in an unencrypted room

### Requirement: Encrypted marker in the header line
The header line of the room and thread buffers of a room known to be encrypted SHALL show ` [encrypted]` right after the room name, before the call marker and the topic.

#### Scenario: Encrypted room with a topic
- **WHEN** the encrypted room "dev" has topic "Daily chat"
- **THEN** the header line shows `dev [encrypted] - Daily chat`

#### Scenario: Unknown encryption
- **WHEN** the encryption of a room is unknown
- **THEN** its header line has no marker
