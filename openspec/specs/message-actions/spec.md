# message-actions Specification

## Purpose

Defines the commands a user runs on the message under the cursor in a room or thread buffer: navigate, react, redact, edit, reply, forward, open threads, jump to the replied message, set the read marker and inspect the raw event.

## Requirements

### Requirement: Message under cursor
Message actions SHALL act on the message that owns the current line. When there is none they SHALL show `No message under the cursor`.

#### Scenario: Action on date separator
- **WHEN** the user presses `r` on a date separator line
- **THEN** `No message under the cursor` is shown

### Requirement: Room mode key bindings
`neoment-room-mode` SHALL bind:
- `RET` compose, `r` reply, `e` edit, `t` thread
- `n`/`p` next/previous message
- `a`/`A` react (emoji/text), `d` redact, `w` forward
- `R` go to replied message, `m` set read marker, `V` show event
- `P` load previous, `L` leave
- `o`/`s` open/save attachment, `u`/`U` upload/upload clipboard, `z` zoom
- `O` audio player menu
- `i` info, `N` notification settings
- `f`/`F` pickers, `l` toggle the room list
- `q` quit, `g` revert

Each key SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

#### Scenario: Player menu key
- **WHEN** the user presses `O` in a room buffer
- **THEN** the audio player menu opens

### Requirement: Message navigation
`n`/`p` SHALL move to the header line of the next/previous message, skipping the current message's other lines and state messages. With no more messages: `No more messages in this direction`.

#### Scenario: Skip state messages
- **WHEN** a membership line sits between two messages and the user presses `n` on the first
- **THEN** the cursor lands on the second message's header

### Requirement: Reactions toggle
`a` SHALL prompt `Select reaction: ` over the emoji table (label → character), and `A` SHALL prompt `Enter reaction: ` for free text. If the user already reacted with that key, the client SHALL redact that reaction. Otherwise it SHALL send `m.reaction` with `m.annotation` on the message's effective id.

#### Scenario: Remove own reaction
- **WHEN** the user picks 👍 on a message they already reacted 👍 to
- **THEN** their reaction event is redacted and no new reaction is sent

### Requirement: Redact
`d` SHALL prompt `Redact message reason: `. Cancelling aborts, and an empty reason is allowed. It then sends `PUT /rooms/<r>/redact/<id>/<txn>` with `{reason}`. Errors show `Error redacting message: <e>`.

#### Scenario: Empty reason
- **WHEN** the user submits an empty reason
- **THEN** the redaction is sent with an empty reason

### Requirement: Edit and reply entry
`e` SHALL open the compose buffer in edit mode, only for the user's own messages; otherwise it shows `You can only edit your own messages`. `r` SHALL open compose in reply mode. `RET` SHALL open compose for a new message, which goes to the thread when used in a thread buffer.

#### Scenario: Edit someone else's message
- **WHEN** the user presses `e` on Bob's message
- **THEN** `You can only edit your own messages` is shown

### Requirement: Threads
`t` on a thread root or thread reply SHALL open or focus the thread buffer `*neoment-thread: <author name> in <room name>*` in a window to the right. The name SHALL NOT contain the root event ID. When the thread root is not loaded, the author name SHALL be `unknown author`. The buffer starts as `Loading thread...`. On a message outside a thread, `t` SHALL open compose to start a thread on it.

#### Scenario: Start thread
- **WHEN** the user presses `t` on a message with no thread
- **THEN** compose opens titled `Sending to thread in <room>`

#### Scenario: Open thread buffer
- **WHEN** the user presses `t` on a thread root sent by Alice in room `dev`
- **THEN** the buffer `*neoment-thread: Alice in dev*` opens in a window to the right

#### Scenario: Thread root not loaded
- **WHEN** the user presses `t` on a thread reply in room `dev` whose root event is not loaded
- **THEN** the thread buffer is named `*neoment-thread: unknown author in dev*`

### Requirement: Go to replied message
`R` SHALL jump to the replied message (matched by id or `edit_data.id`) after pushing the mark, and show `Found replied message`. On a message that is not a reply it shows `This message is not replying to another message`.

#### Scenario: Replied message loaded
- **WHEN** the replied message is in the buffer
- **THEN** the cursor moves to it and `C-u C-SPC` returns to the reply

### Requirement: Load history to find replied message
When the replied message is not loaded, `R` SHALL ask `The replied message is older than the loaded messages. Load more messages?`, load a page and retry. Each time it is still missing it asks `The replied message was not found. Load more messages?`. When history is exhausted it shows `The replied message was not found in the room history`.

#### Scenario: Found after one page
- **WHEN** the replied message arrives with the next history page
- **THEN** the cursor jumps to it after the user confirms once

#### Scenario: History exhausted
- **WHEN** `prev_batch` reaches `End` without finding the message
- **THEN** `The replied message was not found in the room history` is shown

### Requirement: Set read marker
`m` SHALL send `read` and `fully_read` for the message under the cursor and re-render, moving the "New messages" marker.

#### Scenario: Move marker back
- **WHEN** the user presses `m` on an older message
- **THEN** the "New messages" marker appears after that message

### Requirement: Forward
`w` SHALL prompt `Forward to room: ` and send the message's content (markdown, derived from HTML when present) and its attachment (same `mxc_url`, no re-upload) to the chosen room. The forwarded attachment keeps the original attachment type, so its `msgtype` matches the original kind (a sticker is forwarded as `m.image`). Its `filename` is sent only when the original has a non-empty string filename. It then shows `Message forwarded to <room>` and opens that room.

#### Scenario: Forward image
- **WHEN** an image message is forwarded
- **THEN** the new event reuses the original `mxc://` URL

#### Scenario: Forward image without mimetype
- **WHEN** the user forwards an image message, or a sticker, whose event had no `info.mimetype`
- **THEN** the forwarded message has msgtype `m.image`

#### Scenario: Forward attachment without filename
- **WHEN** the user forwards an attachment message whose event had no `filename`
- **THEN** the forwarded content has no `filename` key, and the sent JSON does not contain `"filename":{}`

### Requirement: Show raw event
`V` SHALL show the message's raw event as indented JSON in a pop-up buffer titled `Event: <id>`, closed with `q`. Without an event it shows `Event not found for this message`. Any stored event MUST be shown without error, whatever its shape. This includes JSON arrays of objects, arrays of strings, numbers or booleans, and nested arrays and objects. Each array is shown as a JSON array with its elements in order, and each object as a JSON object.

#### Scenario: State message without event
- **WHEN** the underlying raw event is not stored
- **THEN** `Event not found for this message` is shown

#### Scenario: Event with an array of objects
- **WHEN** the user presses `V` on a message whose event content has `m.url_previews` `[{"matched_url": "https://t.me/iv?rhash=x&url=y"}]`
- **THEN** the `Event: <id>` buffer opens without error and shows `m.url_previews` as a JSON array holding one object whose `matched_url` is `https://t.me/iv?rhash=x&url=y`

#### Scenario: Event with arrays of scalars
- **WHEN** the user presses `V` on a message whose event content has `m.mentions` `{"user_ids": ["@a:s", "@b:s"]}` and a key holding `[1, 2]`
- **THEN** the buffer shows `user_ids` as the JSON array `["@a:s", "@b:s"]` and the other key as `[1, 2]`

#### Scenario: Event with nested arrays
- **WHEN** the user presses `V` on a message whose event holds an array of objects that themselves hold arrays of objects
- **THEN** the buffer shows every level with its original array and object structure

### Requirement: Room info and quit
`i` SHALL open or focus room info in a window to the right, 50 columns wide. `q` SHALL kill the room buffer. `P` SHALL load more history.

#### Scenario: Quit
- **WHEN** the user presses `q` in a room buffer and no thread buffer of that room is open
- **THEN** the room buffer is killed and the room is untracked

#### Scenario: Quit with a thread buffer open
- **WHEN** the user presses `q` in a room buffer while a thread buffer of that room is open
- **THEN** the room buffer is killed, the room stays tracked, and the room list no longer shows the room under Buffers

### Requirement: Forwarding ignores stale attachment info
When a message is forwarded, its saved attachment `mimetype` SHALL be sent only when it is a string, its `size` only when it is a non-negative integer, and its `filename` only when it is a non-empty string; any other saved mimetype or size SHALL be sent as unknown, and any other filename SHALL be left out. When the attachment type gives no msgtype, a mimetype that is not a string SHALL give the msgtype `m.file`. Forwarding SHALL never signal an error because of such values.

#### Scenario: Forwarding a message saved with malformed info
- **WHEN** the user forwards a message whose saved attachment has type `file`, mimetype `3` and size `"5"`, with mxc url `mxc://s/pic`
- **THEN** the forwarded message has msgtype `m.file`, url `mxc://s/pic`, and `info` with `null` mimetype and size, and no error is signaled

#### Scenario: Forwarding a message saved with a malformed filename
- **WHEN** the user forwards a message whose saved attachment has filename `5`
- **THEN** the forwarded content has no `filename` key and no error is signaled
