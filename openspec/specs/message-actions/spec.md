# message-actions Specification

## Purpose

Defines the commands a user runs on the message under the cursor in a room or thread buffer: navigate, react, redact, edit, reply, forward, open threads, jump to the replied message, set the read marker and inspect the raw event.

## Requirements

### Requirement: Message under cursor
Message actions SHALL act on the message that owns the current line. When there is none they SHALL show `No message under the cursor`.

#### Scenario: Action on date separator
- **WHEN** the user presses `r` on a date separator line
- **THEN** `No message under the cursor` is shown

### Requirement: Room mode message keys
`neoment-room-mode` SHALL bind:
- `RET` compose, `r` reply, `e` edit, `t` thread
- `n`/`p` next/previous message
- `a`/`A` react (emoji/text), `d` redact, `w` forward
- `R` go to replied message, `m` set read marker, `V` show event
- `W` show who read the message
- `TAB` expand or cut the reply quote
- `x` pin or unpin the message, `v` list the pinned messages
- `y` send the failed message again, `k` discard it

Each of these keys SHALL call a named interactive command.

#### Scenario: Remap
- **WHEN** the user binds another key to `neoment-room-reply` in `neoment-room-mode-map`
- **THEN** that key starts a reply

#### Scenario: Pin keys
- **WHEN** the user presses `x` on a message, or `v`, in a room or thread buffer
- **THEN** `x` toggles the pin of that message and `v` lists the room's pinned messages

### Requirement: Room mode room keys
`neoment-room-mode` SHALL bind:
- `P` load previous, `L` leave
- `o`/`s` open/save attachment, `u`/`U` upload/upload clipboard, `z` zoom
- `O` open the attachment at point with a chosen program
- `S` send a sticker from the user's image packs
- `i` info, `N` notification settings
- `f`/`F` pickers, `l` toggle the room list
- `q` quit, `g` revert

Each of these keys SHALL call a named interactive command.

#### Scenario: Open with key
- **WHEN** the user presses `O` on an attachment in a room buffer
- **THEN** they are asked which program to open it with

#### Scenario: Player menu key
- **WHEN** the user presses `O` in a room buffer
- **THEN** the audio player menu does not open; it is reached with `M M` or `M-x neoment-player-menu`

#### Scenario: Sticker key
- **WHEN** the user presses `S` in a room or thread buffer
- **THEN** `neoment-room-send-sticker` runs and reads a sticker with `completing-read`

### Requirement: Message navigation
`n`/`p` SHALL move to the header line of the next/previous message, skipping the current message's other lines and state messages. With no more messages: `No more messages in this direction`.

#### Scenario: Skip state messages
- **WHEN** a membership line sits between two messages and the user presses `n` on the first
- **THEN** the cursor lands on the second message's header

### Requirement: Reactions toggle
`a` SHALL prompt `Select reaction: ` over the emoji table (label → character), and `A` SHALL prompt `Enter reaction: ` for free text. If the user already reacted with that key, the client SHALL redact that reaction. Otherwise it SHALL send `m.reaction` with `m.annotation` on the message's effective id. When the key counts as an mxc URI and the message records a shortcode for it, the sent content SHALL also carry that shortcode as `shortcode` and as `com.beeper.reaction.shortcode`.

#### Scenario: Remove own reaction
- **WHEN** the user picks 👍 on a message they already reacted 👍 to
- **THEN** their reaction event is redacted and no new reaction is sent

#### Scenario: Custom reaction sent with its shortcode
- **WHEN** the user reacts with the key `mxc://s/a` on a message that records the shortcode `:party:` for it
- **THEN** the sent content has `key` `mxc://s/a`, `shortcode` `:party:` and `com.beeper.reaction.shortcode` `:party:`

#### Scenario: Emoji reaction carries no shortcode
- **WHEN** the user reacts with 👍
- **THEN** the sent content has neither `shortcode` nor `com.beeper.reaction.shortcode`

### Requirement: Redact
`d` SHALL prompt `Redact message reason: `. Cancelling aborts, and an empty reason is allowed. It then sends `PUT /rooms/<r>/redact/<id>/<txn>` with `{reason}`. Errors show `Error redacting message: <e>`.

#### Scenario: Empty reason
- **WHEN** the user submits an empty reason
- **THEN** the redaction is sent with an empty reason

### Requirement: Edit and reply entry
`e` SHALL open the compose buffer in edit mode, only for the user's own messages; otherwise it shows `You can only edit your own messages`. On the user's own location message, `e` SHALL show `Location messages cannot be edited` and open nothing. `r` SHALL open compose in reply mode. `RET` SHALL open compose for a new message, which goes to the thread when used in a thread buffer.

#### Scenario: Edit someone else's message
- **WHEN** the user presses `e` on Bob's message
- **THEN** `You can only edit your own messages` is shown

#### Scenario: Edit own location message
- **WHEN** the user presses `e` on their own location message
- **THEN** `Location messages cannot be edited` is shown and no compose buffer opens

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

### Requirement: Set read marker
In a room buffer, `m` SHALL send `fully_read` and the receipt chosen by `neoment-read-receipt-type` (`m.read` or `m.read.private`) for the message under the cursor and re-render, moving the "New messages" marker. In a thread buffer, `m` SHALL instead send that receipt type as a threaded receipt (`thread_id` = root) for the reply under the cursor and re-render, leaving the room's read receipt, `fully_read` and unread state unchanged. `m` SHALL also record a read marker hold (see room-timeline).

#### Scenario: Move marker back
- **WHEN** the user presses `m` on an older message
- **THEN** the "New messages" marker appears after that message, and stays there on later re-renders until a newer message arrives

#### Scenario: Private receipt
- **WHEN** `neoment-read-receipt-type` is `private` and the user presses `m` on a message
- **THEN** `m.read.private` and `m.fully_read` are sent for it, and no `m.read`

#### Scenario: Read marker in a thread buffer
- **WHEN** the user presses `m` on the reply `$r1` in the `$root` thread buffer
- **THEN** `POST /rooms/<r>/receipt/m.read/$r1` is sent with `{"thread_id":"$root"}`, no read markers request is sent, and the room's read receipt, `fully_read` and unread state are unchanged

#### Scenario: Read marker on the thread root
- **WHEN** the user presses `m` on the root message in the `$root` thread buffer
- **THEN** no request is sent and `The thread root belongs to the room timeline` is shown

### Requirement: Forward
`w` SHALL prompt `Forward to room: `, offering only rooms where the user can send `m.room.message`, and send the message's content (markdown, from HTML when present) and its attachment (same `mxc_url`, no re-upload) there, then show `Message forwarded to <room>` and open that room. The attachment keeps its type, so `msgtype` matches the original kind. `filename` follows "Forwarded attachment filename"; `info` follows "Attachment info sent again". The caption follows "Forward without a caption".

#### Scenario: Forward image
- **WHEN** an image message is forwarded
- **THEN** the new event reuses the original `mxc://` URL

#### Scenario: Forward image without mimetype
- **WHEN** the user forwards an image message, or a sticker, whose event had no `info.mimetype`
- **THEN** the forwarded message has msgtype `m.image`

#### Scenario: Forward attachment without filename
- **WHEN** the user forwards an attachment message whose event had no `filename` and whose body does not look like a file name
- **THEN** the forwarded content has no `filename` key, and the sent JSON does not contain `"filename":{}`

#### Scenario: Forward image keeps its dimensions
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png", size:10, w:640, h:480}`
- **THEN** the forwarded content's `info` has `w` 640 and `h` 480

#### Scenario: Forward image keeps its size
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png", size:2048}`
- **THEN** the forwarded content's `info` has `size` 2048, and the sent JSON does not contain `"size":null`

#### Scenario: Forward image without a size
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png"}` with no `size`
- **THEN** the forwarded content's `info` is `{mimetype:"image/png"}`, with no `size` key

#### Scenario: Forward image keeps its thumbnail
- **WHEN** the user forwards an image message whose event had `info.thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:64, h:48, mimetype:"image/png"}`
- **THEN** the forwarded content's `info` has that `thumbnail_url` and `thumbnail_info`

#### Scenario: Read-only rooms not offered
- **WHEN** the user presses `w` and is a member of rooms `dev` and `announcements`, and cannot send `m.room.message` in `announcements`
- **THEN** the prompt offers `dev` and not `announcements`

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
`i` SHALL open or focus room info in a window to the right, 50 columns wide. `q` SHALL kill the room buffer; in a room (not thread) buffer its window SHALL then show the most recently used other open room buffer, preferring one no other window of the selected frame shows. With no other room buffer open, Emacs chooses the buffer shown. `P` SHALL load more history.

#### Scenario: Quit
- **WHEN** the user presses `q` in a room buffer and no thread buffer of that room is open
- **THEN** the room buffer is killed and the room is untracked

#### Scenario: Quit with a thread buffer open
- **WHEN** the user presses `q` in a room buffer while a thread buffer of that room is open
- **THEN** the room buffer is killed, the room stays tracked, and the room list no longer shows the room under Buffers

#### Scenario: Quit shows another open room
- **WHEN** room buffers for rooms A, B and C are open, C was used more recently than B, only A is shown, and the user presses `q` in A
- **THEN** A is killed and the same window shows the room buffer of C, rendered, so `f`, `F` and the other room keys work there

#### Scenario: Quit skips rooms shown in other windows
- **WHEN** room buffers for rooms A, B and C are open, C was used more recently than B, A and C are each shown in a window of the frame, and the user presses `q` in A
- **THEN** A's window shows the room buffer of B

#### Scenario: Quit when every other room is shown elsewhere
- **WHEN** room buffers for rooms A, B and C are open, C was used more recently than B, A, B and C are each shown in a window of the frame, and the user presses `q` in A
- **THEN** A is killed and A's window shows the room buffer of C, which is then shown in two windows

#### Scenario: Quit skips thread buffers
- **WHEN** a room buffer for room A and a thread buffer of room B are the only Neoment room or thread buffers, and the user presses `q` in A
- **THEN** A is killed, no room is opened in its place, and Emacs chooses the buffer shown, which may be the thread buffer

#### Scenario: Quit the last room buffer
- **WHEN** the only open room buffer is shown and the user presses `q` in it
- **THEN** the room buffer is killed and Emacs chooses the buffer shown in the window, as before

#### Scenario: Quit in a thread buffer
- **WHEN** a thread buffer is shown in a window, another room buffer is open, and the user presses `q` in the thread buffer
- **THEN** the thread buffer is killed and Emacs chooses the buffer shown in that window, as before

#### Scenario: Other ways of killing a room buffer
- **WHEN** another room buffer is open and the user kills a shown room buffer with `C-x k`
- **THEN** Emacs chooses the buffer shown in the window, as before

### Requirement: Forwarding ignores stale attachment info
When a message is forwarded, its saved attachment `mimetype` SHALL be sent only when a string and its `size` only when a non-negative integer, else left out of `info`, never `null`. Its `filename` SHALL be sent only when a non-empty string; otherwise "Forwarded attachment filename" applies (a file-name body replaces it, else none is sent). A mimetype that is not a string SHALL give `m.file` when the type gives no msgtype. Forwarding SHALL never signal an error because of such values.

#### Scenario: Forwarding a message saved with malformed info
- **WHEN** the user forwards a message whose saved attachment has type `file`, mimetype `3` and size `"5"`, with mxc url `mxc://s/pic`
- **THEN** the forwarded message has msgtype `m.file`, url `mxc://s/pic`, no `info` key and no `null` in the sent JSON, and no error is signaled

#### Scenario: Forwarding a message saved with a malformed filename
- **WHEN** the user forwards a message whose saved attachment has filename `5` and whose body does not look like a file name
- **THEN** the forwarded content has no `filename` key and no error is signaled

#### Scenario: Malformed filename replaced by a file-name body
- **WHEN** the user forwards an image message whose saved attachment has filename `5`, mimetype `image/png`, and whose body is `pic.png`
- **THEN** the forwarded content has `filename` `pic.png` and no error is signaled

### Requirement: Edit keeps the attachment
Editing the user's own message that has an mxc attachment SHALL open the compose buffer with that attachment: its type, mxc url, filename and info, as kept for forwarding (see "Attachment info sent again"). The sent edit therefore keeps the attachment in `m.new_content` and only changes the caption (see message-compose "Edit with an attachment").

#### Scenario: Edit an image caption
- **WHEN** the user edits their image message `a.png` (`mxc://s/a`, `image/png`, size 10, 640x480) with caption `old`, and sends `new`
- **THEN** `m.new_content` has `msgtype` `m.image`, `body` `new`, `filename` `a.png`, `url` `mxc://s/a` and `info` with `mimetype` `image/png`, `size` 10, `w` 640 and `h` 480

#### Scenario: Edit a file message keeps it a file
- **WHEN** the user edits their file message `r.pdf` (`mxc://s/r`, `application/pdf`) and sends a new caption
- **THEN** `m.new_content` has `msgtype` `m.file` and `url` `mxc://s/r`, not `m.text`

#### Scenario: Edit names the attachment
- **WHEN** the user edits their attachment message `a.png` in room `dev`
- **THEN** the compose buffer is named `*neoment-compose: Editing message on dev with the attachment a.png*`

#### Scenario: Edit a message whose earlier edit lost the attachment
- **WHEN** the user edits their image message that a previous edit sent as plain `m.text` in `m.new_content`, and that neoment still shows with the original image
- **THEN** the new edit's `m.new_content` carries the image's `msgtype`, `url` and `info` again

#### Scenario: Edit a text message
- **WHEN** the user edits their own text message without an attachment
- **THEN** the compose buffer has no attachment and the edit's `m.new_content` has `msgtype` `m.text`

### Requirement: Edit of an attachment with no filename field
When the edited attachment has no `filename` and the message body counts as its file name (the body looks like a file name matching the attachment's mimetype, the rule the timeline uses to hide the caption), that body SHALL be used as the edit's attachment filename. A cleared caption then falls back to it, and `m.new_content` carries it as `filename`. Otherwise the attachment keeps having no filename.

#### Scenario: Old-style attachment with its name in the body
- **WHEN** the user edits their image message that has no `filename`, body `cat.png` and mimetype `image/png`, and sends an empty caption
- **THEN** `m.new_content` has `body` `cat.png` and `filename` `cat.png`, and no `format` or `formatted_body`

#### Scenario: No filename and a real caption
- **WHEN** the user edits their image message that has no `filename`, body `look at this` and mimetype `image/png`, and sends an empty caption
- **THEN** `m.new_content` has `body` `attachment` and no `filename` key

### Requirement: Attachment info sent again
When an attachment shown in the timeline is sent again, by an edit or a forward, its `info` SHALL keep `mimetype` only when it is a string and `size` only when it is a non-negative integer, else each is left out, never `null`. It SHALL also keep `w` and `h` when positive integers, `duration` when a non-negative integer, and `thumbnail_url` when the thumbnail has an mxc url, with `thumbnail_info` holding its valid `w`, `h` and `mimetype`. Other values SHALL be left out without error.

#### Scenario: Video keeps its size, duration and thumbnail
- **WHEN** a video message with `info` `{mimetype:"video/mp4", size:100, duration:5000, w:1280, h:720, thumbnail_url:"mxc://s/t", thumbnail_info:{w:320, h:240, mimetype:"image/jpeg"}}` is edited or forwarded
- **THEN** the sent `info` has `size` 100, `w` 1280, `h` 720, `duration` 5000, `thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:320, h:240, mimetype:"image/jpeg"}`

#### Scenario: Saved attachment with malformed extra info
- **WHEN** a message whose saved image attachment has width `"640"` and duration `-1` is edited or forwarded
- **THEN** the sent `info` has no `w` and no `duration`, and no error is signaled

#### Scenario: Attachment without extra info
- **WHEN** a file message with mimetype `application/pdf`, size 10 and no `w`, `h`, `duration` or thumbnail is edited or forwarded
- **THEN** the sent `info` has only `mimetype` and `size`

#### Scenario: File without a size
- **WHEN** a file message whose event had `info` `{mimetype:"application/pdf"}` is edited or forwarded
- **THEN** the sent `info` is `{mimetype:"application/pdf"}`, with no `size` key

#### Scenario: Nothing to keep
- **WHEN** a file message whose event had no `info` is edited or forwarded
- **THEN** the sent content has no `info` key

### Requirement: Stickers cannot be edited
On the user's own sticker, `e` SHALL show `Stickers cannot be edited` and open no compose buffer, so no `m.room.message` replacement of an `m.sticker` event is ever sent. On another user's sticker, `e` SHALL show `You can only edit your own messages`, as for any other message. Editing the user's own `m.room.message` messages, including images, is unchanged.

#### Scenario: Edit own sticker
- **WHEN** the user presses `e` on their own sticker
- **THEN** `Stickers cannot be edited` is shown, no compose buffer opens and nothing is sent

#### Scenario: Edit someone else's sticker
- **WHEN** the user presses `e` on Bob's sticker
- **THEN** `You can only edit your own messages` is shown

#### Scenario: Edit own image message still works
- **WHEN** the user presses `e` on their own `m.image` message
- **THEN** the compose buffer opens in edit mode with the image attachment

### Requirement: Edit keeps an emote or notice
Editing the user's own `m.emote` or `m.notice` message with `e` SHALL send an edit that keeps that msgtype (see message-compose "Edit msgtype"), so other clients still show it as an emote or a notice. This SHALL hold for a message whose current version came from an earlier edit, and for the room's last message loaded from the cache.

#### Scenario: Edit an emote
- **WHEN** the user presses `e` on their own `m.emote` message `waves`, changes the text to `waves back` and sends
- **THEN** the sent edit has `msgtype` `m.emote` and `m.new_content` `{msgtype:"m.emote", body:"waves back", ...}`

#### Scenario: Edit a notice
- **WHEN** the user presses `e` on their own `m.notice` message and sends a new text
- **THEN** the sent edit and its `m.new_content` have `msgtype` `m.notice`

#### Scenario: Edit an emote edited before
- **WHEN** the user's own emote was already edited by an edit whose `m.new_content` has msgtype `m.emote`, and the user edits it again
- **THEN** the new edit's `m.new_content` has `msgtype` `m.emote`

#### Scenario: Edit a cached emote
- **WHEN** the room's last message, the user's own emote, was loaded from the cache and the user edits it
- **THEN** the edit's `m.new_content` has `msgtype` `m.emote`

#### Scenario: Edit a text message
- **WHEN** the user edits their own `m.text` message
- **THEN** the sent edit and its `m.new_content` have `msgtype` `m.text`

### Requirement: Forwarded attachment filename
A forwarded attachment's `filename` SHALL be the original's when it is a non-empty string. Without one, it SHALL be the message's plain body when that body looks like a file name for the attachment's mimetype; otherwise no `filename` is sent.

#### Scenario: Forward attachment whose body is a file name, without filename
- **WHEN** the user forwards an image message whose event had `body` `my_file_name.png`, mimetype `image/png` and no `filename`
- **THEN** the forwarded content has `filename` `my_file_name.png`

#### Scenario: Body that is not a file name
- **WHEN** the user forwards an image message whose event had `body` `a picture` and no `filename`
- **THEN** the forwarded content has no `filename` key

### Requirement: Forward without a caption
When a forwarded message has an attachment and its plain body equals the forwarded `filename`, the message has no caption: the forwarded content's `body` SHALL be that filename, with no `format` or `formatted_body`. Any other body is forwarded as a caption, as markdown from HTML when present.

#### Scenario: Forward attachment whose body is its filename
- **WHEN** the user forwards an image message whose event had `body` `my_file_name.png` and `filename` `my_file_name.png`
- **THEN** the forwarded content has `body` `my_file_name.png`, `filename` `my_file_name.png`, and no `format` or `formatted_body`

#### Scenario: Forward attachment whose body is a file name, without filename, captionless
- **WHEN** the user forwards an image message whose event had `body` `my_file_name.png`, mimetype `image/png` and no `filename`
- **THEN** the forwarded content has `body` `my_file_name.png` and no `format` or `formatted_body`

#### Scenario: Forward attachment with a caption
- **WHEN** the user forwards an image message whose event had `body` `look **here**`, a `formatted_body` `look <strong>here</strong>` and `filename` `a.png`
- **THEN** the forwarded content has `body` `look **here**`, `filename` `a.png`, `format` `org.matrix.custom.html` and a `formatted_body` with the HTML of the caption

### Requirement: Room command menu key
`neoment-room-mode` SHALL bind `M` to a named interactive command that opens the room command menu. The menu SHALL be a keyboard menu that stays open until the user picks an entry or quits it, and it SHALL not move point or change the buffer.

#### Scenario: Open the menu
- **WHEN** the user presses `M` in a room or thread buffer
- **THEN** the room command menu opens and point stays where it was

#### Scenario: Quit the menu
- **WHEN** the user presses `M` and then `C-g`
- **THEN** the menu closes and no room command runs

### Requirement: Room command menu entries
The room command menu SHALL have one entry for each command bound directly in `neoment-room-mode-map`, except the menu itself, under the same key as that binding. Keys inherited from the parent keymap SHALL not be listed. Picking an entry SHALL run its command in the room buffer, at point, exactly as pressing the key directly does.

#### Scenario: Edit from the menu
- **WHEN** the user presses `M e` on their own message
- **THEN** a compose buffer opens to edit that message, as with `e`

#### Scenario: Forward from the menu
- **WHEN** the user presses `M w` on a message
- **THEN** the message is forwarded, as with `w`

#### Scenario: Compose from the menu
- **WHEN** the user presses `M RET` in a room buffer
- **THEN** the same command as `RET` runs

#### Scenario: Key without a message
- **WHEN** the user presses `M r` on a date separator line
- **THEN** `No message under the cursor` is shown, as with `r`

#### Scenario: Every room key is listed
- **WHEN** a command is bound to a key directly in `neoment-room-mode-map`
- **THEN** the room command menu has an entry for that command under that key

#### Scenario: Send sticker in the Attachments group
- **WHEN** the user presses `M` in a room buffer
- **THEN** the *Attachments* group has `S` "Send sticker", which runs `neoment-room-send-sticker` as the room key `S` does

### Requirement: Player menu from the room command menu
The room command menu SHALL bind `M` to the audio player menu.

#### Scenario: M M opens the player menu
- **WHEN** the user presses `M M` in a room buffer
- **THEN** the audio player menu opens

### Requirement: Show who read a message
`W` SHALL list, for the message under the cursor, the other members whose receipt in the buffer's thread is at or after it (see Read receipt placement), newest receipt first, each with their name, user id and the local date and time of their receipt, in a read-only `*neoment-read-receipts*` buffer that `q` closes. It SHALL work whether or not receipt lines are shown. With no such member it SHALL show `Nobody else has read this message yet`.

#### Scenario: Readers listed
- **WHEN** the cursor is on `hi`, Bob's receipt is on `hi` (read at 10:32) and Carol's on the later `bye`
- **THEN** a buffer lists Carol and Bob, Bob with the time 10:32

#### Scenario: Nobody has read it
- **WHEN** the cursor is on the newest message and no other member's receipt is on it
- **THEN** `Nobody else has read this message yet` is shown

#### Scenario: From the menu
- **WHEN** the user presses `M W` on a message
- **THEN** the same command as `W` runs

#### Scenario: No message
- **WHEN** the user presses `W` on a date separator line
- **THEN** `No message under the cursor` is shown

### Requirement: Set read marker failure
When the request sent by `m` fails, in a room or a thread buffer, the client SHALL show `Failed to set the read marker: <e>` and remove the read marker hold `m` recorded.

#### Scenario: Setting the read marker fails
- **WHEN** the user presses `m` on `$1` in a room buffer and the read markers request fails with `M_FORBIDDEN`
- **THEN** `Failed to set the read marker: M_FORBIDDEN` is shown and no hold is kept, so the next automatic read marking sends read markers

#### Scenario: Setting a thread read marker fails
- **WHEN** the user presses `m` on `$r1` in the `$root` thread buffer and the receipt request fails with `M_FORBIDDEN`
- **THEN** `Failed to set the read marker: M_FORBIDDEN` is shown and no hold is kept for `$root`

### Requirement: Toggle reaction at point
RET or mouse-1 on a reaction bubble SHALL toggle the user's own reaction with that bubble's key on its message, as the Reactions toggle does. RET anywhere else keeps its usual binding.

#### Scenario: Join a custom reaction
- **WHEN** the cursor is on the bubble of `mxc://s/a` (shortcode `:party:`) that the user has not reacted with, and the user presses RET
- **THEN** an `m.reaction` with key `mxc://s/a` and shortcode `:party:` is sent for that message, and no compose buffer opens

#### Scenario: Leave a reaction
- **WHEN** the cursor is on the 👍 bubble that includes the user's own reaction, and the user presses RET
- **THEN** the user's 👍 reaction is redacted

#### Scenario: RET off a bubble
- **WHEN** the cursor is on message text, not on a reaction bubble, and the user presses RET
- **THEN** the compose buffer opens as before

### Requirement: Composing refused without send permission
When the user cannot send `m.room.message` in the room, `RET`, `r`, `e`, `u`, `U`, and `t` on a message outside a thread SHALL show the error `You do not have permission to post to this room` and SHALL NOT open a compose buffer. `u` and `U` SHALL refuse before prompting or uploading. `t` on a thread message still opens the thread buffer.

#### Scenario: New message in a read-only room
- **WHEN** the user presses `RET` in a room where they cannot send `m.room.message`
- **THEN** `You do not have permission to post to this room` is shown and no compose buffer opens

#### Scenario: Upload in a read-only room
- **WHEN** the user presses `u` in a room where they cannot send `m.room.message`
- **THEN** the error is shown, no file name is asked for and nothing is uploaded

#### Scenario: New message in a thread buffer of a read-only room
- **WHEN** the user presses `RET` in a thread buffer of a room where they cannot send `m.room.message`
- **THEN** the error is shown and no compose buffer opens

#### Scenario: Reading a thread in a read-only room
- **WHEN** the user presses `t` on a thread root in a room where they cannot send `m.room.message`
- **THEN** the thread buffer opens

#### Scenario: Starting a thread in a read-only room
- **WHEN** the user presses `t` on a message with no thread in a room where they cannot send `m.room.message`
- **THEN** the error is shown and no compose buffer opens

#### Scenario: Room that allows posting
- **WHEN** the user presses `RET` in a room where they can send `m.room.message`
- **THEN** the compose buffer opens as before

### Requirement: Reacting refused without permission
When the user cannot send `m.reaction` in the room and the message at point has no reaction of the user, `a` and `A` SHALL show the error `You do not have permission to react in this room` without asking for a reaction. When the message has a reaction of the user, they SHALL still ask; picking a key they have not already reacted with SHALL show that error and send nothing. Picking a key they already reacted with SHALL remove that reaction as described in "Removing own reaction".

#### Scenario: React in a room that forbids reactions
- **WHEN** the user presses `a` on a message they have not reacted to, in a room where they cannot send `m.reaction`
- **THEN** `You do not have permission to react in this room` is shown, no reaction is asked for and no event is sent

#### Scenario: Remove own reaction in a room that forbids reactions
- **WHEN** the user picks 👍 with `a` on a message they already reacted 👍 to, in a room where they cannot send `m.reaction` but can send `m.room.redaction`
- **THEN** their reaction event is redacted

#### Scenario: Join a reaction from its bubble in a room that forbids reactions
- **WHEN** the user presses `RET` on the bubble of a reaction they have not added, in a room where they cannot send `m.reaction`
- **THEN** `You do not have permission to react in this room` is shown and no event is sent

### Requirement: Removing own reaction
Picking, with `a` or `A`, a key the user already reacted with, or pressing `RET` on a bubble of their own reaction, SHALL redact that reaction when the user can send `m.room.redaction` in the room. Otherwise the client SHALL show `You do not have permission to remove reactions in this room` and send nothing.

#### Scenario: Remove own reaction without redaction permission
- **WHEN** the user picks 👍 with `a` on a message they already reacted 👍 to, in a room where they cannot send `m.room.redaction`
- **THEN** `You do not have permission to remove reactions in this room` is shown and nothing is sent

#### Scenario: Remove own reaction from its bubble without redaction permission
- **WHEN** the user presses `RET` on the bubble of their own reaction, in a room where they cannot send `m.room.redaction`
- **THEN** `You do not have permission to remove reactions in this room` is shown and nothing is sent

### Requirement: Toggle reply quote
`TAB` SHALL switch the reply quote of the message at point between cut and full, with the cursor on any line of that message: quote, body, inline image, reactions, thread bubble or receipts. Other messages SHALL NOT change.

#### Scenario: Expand from the body
- **WHEN** the cursor is on the body of a reply whose quote is cut and the user presses `TAB`
- **THEN** the whole quote is shown without `…`

#### Scenario: Cut again
- **WHEN** the user presses `TAB` on a reply whose long quote is expanded
- **THEN** the quote is cut to the limit again

#### Scenario: From the menu
- **WHEN** the user presses `M TAB` on a reply whose quote is cut
- **THEN** the quote is expanded, as with `TAB`

### Requirement: Cursor after toggling a reply quote
Toggling a quote SHALL keep the cursor on the same text of the message, also when the toggle draws other changes of the timeline not shown yet. When that text is gone, the cursor SHALL stay in the message. When the quoted text under the cursor gets hidden, the cursor SHALL move to the last quoted line shown.

#### Scenario: Cursor on the body
- **WHEN** the cursor is on the word `agree` in the body of a reply and the user presses `TAB` twice
- **THEN** the cursor is on `agree` after each press

#### Scenario: Reaction not shown yet
- **WHEN** the cursor is on the word `agree` in the body of a reply, a reaction to it arrived but is not drawn yet, and the user presses `TAB`
- **THEN** the reaction is shown and the cursor is on `agree`

#### Scenario: Cursor on text that gets hidden
- **WHEN** the cursor is on the tenth line of an expanded quote and the user presses `TAB`
- **THEN** the cursor is on the last quoted line shown, the one ending in `…`

### Requirement: Toggle without a cut quote
When there is no quote to switch, `TAB` SHALL change nothing and say why: `No message under the cursor` off a message, `This message is not replying to another message` on a message that is not a reply, and `The reply quote is already shown in full` when the quote fits in the limit, there is no limit, or the replied message is not loaded yet.

#### Scenario: Not a reply
- **WHEN** the user presses `TAB` on a message that is not a reply
- **THEN** `This message is not replying to another message` is shown

#### Scenario: Short quote
- **WHEN** the user presses `TAB` on a reply to `hi`
- **THEN** `The reply quote is already shown in full` is shown and the buffer does not change

#### Scenario: Attachment without a caption
- **WHEN** the user presses `TAB` on a reply to an audio message without a caption
- **THEN** `The reply quote is already shown in full` is shown

#### Scenario: Date separator
- **WHEN** the user presses `TAB` on a date separator
- **THEN** `No message under the cursor` is shown

### Requirement: Redact permission check
Before prompting for a reason, `d` SHALL check the Redaction permission rule (see `room-permissions`). On someone else's message without the `redact` level it SHALL show `You need power level <n> to redact other people's messages`; without the level to send `m.room.redaction` it SHALL show `You need power level <n> to redact messages`. In both cases it SHALL prompt nothing and send nothing.

#### Scenario: Someone else's message without the level
- **WHEN** the user has level 0, `redact` is 50, and the user presses `d` on a message from `@b:s`
- **THEN** `You need power level 50 to redact other people's messages` is shown, no reason is asked and no request is sent

#### Scenario: Own message without the redact level
- **WHEN** the user has level 0, `redact` is 50, and the user presses `d` on their own message
- **THEN** the reason is asked and the redaction is sent

### Requirement: Room mode moderation keys
`neoment-room-mode` SHALL bind `I` to invite a user to the room, `K` to kick, `B` to ban and `+` to set a member's power level. Each SHALL call a named interactive command. `K`, `B` and `+` SHALL act on the sender of the message under the cursor; with a prefix argument, or when there is no message under the cursor, they SHALL read the member with `completing-read` over the room's members (other than the user, except for `+`), each candidate showing the user id and the display name.

#### Scenario: Kick the sender at point
- **WHEN** the user presses `K` on a message from `@b:s`
- **THEN** the kick confirmation names `@b:s`

#### Scenario: No message under the cursor
- **WHEN** the user presses `B` on a date separator line
- **THEN** a member is read with `completing-read` and the ban targets the chosen member

#### Scenario: Prefix argument
- **WHEN** the user presses `C-u K` on a message from `@b:s`
- **THEN** a member is read with `completing-read` instead of using `@b:s`

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level, `X` unban and `&` open the report menu, and a *Room settings* group with `E` set the room name, `T` set the room topic, `c` set the room avatar from a file, `C` set it from the clipboard image, `D` remove it, `J` change who can join, `H` set the history visibility, `G` set the guest access, `=` change a permission, `%` toggle read-only and `#` open the addresses menu.

#### Scenario: Unban from the menu
- **WHEN** the user presses `M X` in a room where they may ban and kick
- **THEN** the unban prompt opens

#### Scenario: Set the avatar from the menu
- **WHEN** the user presses `M c` in a room where they may send `m.room.avatar`
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Change the join rule from the menu
- **WHEN** the user presses `M J` in a room where they may send `m.room.join_rules`
- **THEN** `Who can join <room>: ` is read with `completing-read`

#### Scenario: Set the history visibility from the menu
- **WHEN** the user presses `M H` in a room where they may send `m.room.history_visibility`
- **THEN** the history visibility prompt opens

#### Scenario: Set the guest access from the menu
- **WHEN** the user presses `M G` in a room where they may send `m.room.guest_access`
- **THEN** the guest access prompt opens

#### Scenario: Change a permission from the menu
- **WHEN** the user presses `M =` in a room where they may send `m.room.power_levels`
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: Toggle read-only from the menu
- **WHEN** the user presses `M %` in a room where they may send `m.room.power_levels`
- **THEN** the read-only toggle runs on the room of the room buffer

### Requirement: Report entry in the Message group of the room command menu
The *Message* group of the room command menu SHALL have `!` report the message, as the room buffer key.

#### Scenario: Report a message from the menu
- **WHEN** the user presses `M !` on a message
- **THEN** the message is reported, as with `!`, and the read-only toggle does not run

### Requirement: Inapt entries in the room command menu
An entry of the *Moderation* or *Room settings* group of the room command menu that the user's power level does not allow (see `room-permissions`, ignoring the target) SHALL be shown as inapt and cannot be picked; with unknown power levels every entry is available. The report entries need no power level and SHALL never be inapt.

#### Scenario: Regular member's menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M`
- **THEN** the kick, ban, unban, set power level, room name, room topic, the three avatar entries, the join rule entry, the history visibility entry, the guest access entry, the permission entry and the read-only entry are inapt, and the invite entry, the report entry `&` and the message report entry `!` are available

### Requirement: Addresses menu from the room command menu
The *Room settings* group of the room command menu SHALL have `#` `Addresses`, opening a menu with `a` add an address, `D` remove an address, `m` set the main address, `p` set the alternative addresses and `v` toggle the room directory, each acting on the room of the room buffer (see `room-moderation`).

#### Scenario: Add an address from the menu
- **WHEN** the user presses `M # a` in a joined room
- **THEN** `New address: #` is read

#### Scenario: Toggle the directory from the menu
- **WHEN** the user presses `M # v` in a joined room
- **THEN** the room's directory visibility is fetched and the publish or remove question is asked

### Requirement: Inapt entries in the addresses menu
In the addresses menu, `m` and `p` SHALL be inapt when the user's power level does not allow sending `m.room.canonical_alias`; with unknown power levels they are available. `a`, `D` and `v` SHALL always be available, since the server decides.

#### Scenario: Regular member's addresses menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M #`
- **THEN** `m` and `p` are inapt and `a`, `D` and `v` are available

### Requirement: My profile menu from the room command menu
The *Room* group of the room command menu SHALL have `@` `My profile here`, opening a menu with `n` set my name here, `a` set my avatar here and `A` reset my avatar here, each acting on the room of the room buffer (see `user-profile`). The entries need no power level and are never inapt.

#### Scenario: Set the room name from the menu
- **WHEN** the user presses `M @ n` in the room buffer of the joined room `Dev`
- **THEN** `Display name in Dev: ` is read

#### Scenario: Reset the room avatar from the menu
- **WHEN** the user presses `M @ A` in the room buffer of `Dev`
- **THEN** `Use your profile avatar in Dev? ` is asked

### Requirement: Send again and discard keys
With the cursor on any line of a message that was not sent, `y` SHALL send it again and `k` SHALL discard it. While a message is being sent, or is confirmed and has not come back through sync yet, both SHALL show `This message is already being sent` and do nothing. Anywhere else they SHALL show `No unsent message under the cursor`. In the room command menu both SHALL be greyed out unless the cursor is on a message that was not sent.

#### Scenario: Send again
- **WHEN** the user presses `y` on the reason line of a failed message
- **THEN** the message is sent again and is marked as being sent

#### Scenario: Discard
- **WHEN** the user presses `k` on a failed message
- **THEN** it disappears from the timeline and nothing is sent

#### Scenario: Pressed while sending
- **WHEN** the user presses `y` or `k` on a message being sent
- **THEN** no request is sent, the message stays, and `This message is already being sent` is shown

#### Scenario: On a normal message
- **WHEN** the user presses `k` on a received message
- **THEN** `No unsent message under the cursor` is shown and nothing changes

### Requirement: Message commands on a local echo
On a line of a local echo, the commands that act on the message under the cursor SHALL show `This message is not in the room yet` and send nothing. Moderation commands SHALL ask for the member, as they do off a message. `n` and `p` SHALL stop on echoes, and copying their text SHALL work as for any message.

#### Scenario: Reply to an echo
- **WHEN** the user presses `r`, `e`, `t`, `a`, `d`, `w`, `m`, `x`, `V`, `W`, `o` or `!` on a message being sent
- **THEN** `This message is not in the room yet` is shown, no request is sent and no buffer opens

#### Scenario: Compose after a failure
- **WHEN** the cursor is on a failed message and the user presses `RET`
- **THEN** an empty compose buffer opens and the failed message is not sent again

#### Scenario: Copy
- **WHEN** the user copies the text of a failed message `**hello**`
- **THEN** the kill ring receives `**hello**`, without the mark or the reason

### Requirement: Report a message
`!` SHALL report the message under the cursor to the user's homeserver admins. It SHALL ask `Report the message "<preview>" from <member> to your homeserver admins? ` with `y-or-n-p`, then read `Reason for reporting this message (optional): `, then send the event report for the message's original event id, never the id of an edit. Answering no or quitting a prompt SHALL send nothing. `!` SHALL be bound in room and thread buffers.

#### Scenario: Report key
- **WHEN** the user presses `!` on a message in a room or thread buffer
- **THEN** the report question for that message is asked

#### Scenario: Report a message with a reason
- **WHEN** the user presses `!` on the message `buy cheap pills` from `@b:s` in `Dev`, answers `y` and enters `spam`
- **THEN** an event report for that message's event id is sent with the reason `spam`

#### Scenario: Edited message
- **WHEN** the user presses `!` on a message that was edited, and confirms
- **THEN** the report names the event id of the original message, not the id of the edit

#### Scenario: Decline the confirmation
- **WHEN** the user presses `!` on a message and answers `n`
- **THEN** no reason is asked and no request is sent

#### Scenario: Quit the reason prompt
- **WHEN** the user presses `!`, answers `y` and then `C-g` at the reason prompt
- **THEN** no request is sent

#### Scenario: No message under the cursor
- **WHEN** the user presses `!` on a date separator line
- **THEN** `No message under the cursor` is shown and nothing is asked

#### Scenario: Thread buffer
- **WHEN** the user presses `!` on a reply in a thread buffer and confirms
- **THEN** the event report is sent for that reply in the thread's room

### Requirement: Report confirmation preview
The preview in the report question SHALL be the first non-blank line of the message body, trimmed and cut to 40 columns with an ellipsis when longer. For a message whose body is empty it SHALL be the attachment label; when there is neither, the question SHALL be `Report the message from <member> to your homeserver admins? `.

#### Scenario: Long message
- **WHEN** the user presses `!` on a message whose first line is 100 characters long
- **THEN** the question shows its first 39 columns followed by `…`

#### Scenario: Attachment without a caption
- **WHEN** the user presses `!` on an image `cat.png` sent without a caption
- **THEN** the question shows `cat.png` as the preview

#### Scenario: Redacted message
- **WHEN** the user presses `!` on a redacted message from `@b:s`
- **THEN** the question is `Report the message from @b:s to your homeserver admins? ` and, once confirmed, the report is sent for its event id

### Requirement: Own message is not reported
`!` SHALL refuse a message the user sent with `You cannot report your own message`, before any prompt, and send nothing.

#### Scenario: Report own message
- **WHEN** the user presses `!` on their own message
- **THEN** `You cannot report your own message` is shown, nothing is asked and no request is sent

### Requirement: Report menu from the room command menu
The *Moderation* group of the room command menu SHALL have `&` `Report`, opening a menu titled for reporting to the homeserver admins with `m` report the message under the cursor, `r` report the room and `u` report a user, each acting as the matching command does in the room buffer (see `room-moderation`). The report entries need no power level and are never inapt.

#### Scenario: Report the room from the menu
- **WHEN** the user presses `M & r` in the room buffer of the joined room `Dev`
- **THEN** `Report Dev to your homeserver admins? ` is asked

#### Scenario: Report the sender from the menu
- **WHEN** the user presses `M & u` on a message from `@b:s`
- **THEN** the user report question names `@b:s`

#### Scenario: Report a message from the menu
- **WHEN** the user presses `M & m` on a message from `@b:s`
- **THEN** the same command as `!` runs on that message

### Requirement: Open the room's call
`neoment-room-mode` SHALL bind `Z` to a named command that opens the room's call in a browser with `browse-url`. The URL is `neoment-call-url-format` (default `https://app.element.io/#/room/%s`) with each `%s` replaced by the URL-encoded room id. Other text in the format, a literal `%` included, SHALL be kept as is. The command SHALL work from any point in a room or thread buffer, whether or not a call is active, and SHALL not move point.

#### Scenario: Open the call
- **WHEN** the user presses `Z` anywhere in the buffer of `!abc:s`
- **THEN** `browse-url` is called with `https://app.element.io/#/room/%21abc%3As` and point stays where it was

#### Scenario: No active call
- **WHEN** the user presses `Z` in a room with no active call
- **THEN** the call URL is still opened, so the user can start a call there

#### Scenario: Custom URL format
- **WHEN** `neoment-call-url-format` is `https://call.example.org/room/%s` and the user presses `Z` in `!abc:s`
- **THEN** `browse-url` is called with `https://call.example.org/room/%21abc%3As`

#### Scenario: Literal percent in the URL format
- **WHEN** `neoment-call-url-format` is `https://call.example.org/%23/room/%s` and the user presses `Z` in `!abc:s`
- **THEN** `browse-url` is called with `https://call.example.org/%23/room/%21abc%3As`

#### Scenario: From a thread buffer
- **WHEN** the user presses `Z` in a thread buffer of `!abc:s`
- **THEN** the call URL of `!abc:s` is opened

### Requirement: Open call entry in the room command menu
The *Room* group of the room command menu SHALL have `Z` "Open call in browser", which runs the same command as the room key `Z`.

#### Scenario: Open call from the menu
- **WHEN** the user presses `M Z` in a room buffer
- **THEN** the room's call URL is opened, as with `Z`

### Requirement: Go to an unloaded replied message
When the replied message is not shown, `R` SHALL go to it as in room-timeline "Go to an event", with no question: one context request, then point on the parent in the room buffer. On failure the message of room-timeline "Event not found" SHALL be shown and point SHALL not move.

#### Scenario: Parent from last month
- **WHEN** the user presses `R` on a reply whose parent is not loaded
- **THEN** no question is asked, one context request is sent, and point is on the parent in a detached view

#### Scenario: Parent not visible
- **WHEN** the context request fails with `M_NOT_FOUND`
- **THEN** `The message could not be found or you cannot see it` is shown and the buffer does not change

### Requirement: Replied message outside the thread
In a thread buffer, `R` on a reply whose parent is not in the thread SHALL go to the parent in the room buffer of the same room, selecting it and loading the parent's window when the room buffer does not show it.

#### Scenario: Parent in the main timeline
- **WHEN** the user presses `R` in a thread buffer on a reply that quotes a main-timeline message
- **THEN** the room buffer is selected with point on that message

### Requirement: Room mode timeline keys
`neoment-room-mode` SHALL bind `>` to load newer messages of a detached view and `.` to return to the live timeline. In the live view `>` SHALL move point to the end of the buffer, as `special-mode` does. Each SHALL call a named interactive command.

#### Scenario: Newer messages key
- **WHEN** the user presses `>` in a detached view
- **THEN** `neoment-room-load-newer` loads the next newer page

#### Scenario: Newer messages key in the live view
- **WHEN** the user presses `>` in the live view
- **THEN** point moves to the end of the buffer and no request is sent

#### Scenario: Live key
- **WHEN** the user presses `.` in a detached view
- **THEN** `neoment-room-goto-live` shows the live timeline

### Requirement: Timeline entries in the room command menu
`neoment-room-menu` SHALL list `>` "Load newer messages" and `.` "Go to latest messages" in its *Navigate* group, running the same commands as the room keys. The `>` entry SHALL be inapt in the live view.

#### Scenario: Live view menu
- **WHEN** the user presses `M` in the live view
- **THEN** the *Navigate* group shows `>` "Load newer messages" as inapt and `.` "Go to latest messages" as usable

#### Scenario: Go to latest from the menu
- **WHEN** the user presses `M .` in a detached view
- **THEN** the live timeline is shown, as with `.`

### Requirement: Poll vote key
`neoment-room-mode` SHALL bind `Q` to a named interactive vote command, and the *Message* group of the room command menu SHALL have `Q` "Vote in poll" running the same command. On a line of a message without poll data the command SHALL show `No poll under the cursor`.

#### Scenario: Menu entry
- **WHEN** the user presses `M Q` on a poll's question line
- **THEN** the same command as `Q` runs

#### Scenario: Not a poll
- **WHEN** the user presses `Q` on a plain message
- **THEN** `No poll under the cursor` is shown and nothing is sent

### Requirement: Voting on an answer from point
On an answer line, the vote command SHALL change the user's current selection by that answer and send it. In a single-choice poll, an unselected answer becomes the only selection, and the selected answer is removed. In a multiple-choice poll the answer is toggled. Adding past `max_selections` SHALL show `You can choose at most <n> answers` and send nothing.

#### Scenario: Pick an answer
- **WHEN** the user has no vote on a single-choice poll and presses `RET` on `Sushi` (`b`)
- **THEN** a response with selections `["b"]` is sent

#### Scenario: Change a single choice
- **WHEN** the user's vote is `a` and they press `RET` on `b`
- **THEN** a response with selections `["b"]` is sent

#### Scenario: Remove a single choice
- **WHEN** the user's vote is `b` and they press `RET` on `b`
- **THEN** a response with selections `[]` is sent

#### Scenario: Toggle in a multiple-choice poll
- **WHEN** a poll allows 2 selections, the user's vote is `["a"]` and they press `Q` on `b`, then later on `a`
- **THEN** responses with `["a", "b"]` and then `["b"]` are sent

#### Scenario: Too many selections
- **WHEN** a poll allows 2 selections, the user's vote is `["a", "b"]` and they press `RET` on `c`
- **THEN** `You can choose at most 2 answers` is shown and nothing is sent

### Requirement: Voting with completion
Elsewhere on a poll, the vote command SHALL read the choice with completion over `<n>. <answer>` labels, numbered in poll order: one answer for a single-choice poll, up to `max_selections` comma-separated answers otherwise, starting from the current selection. Empty input with a vote SHALL ask `Remove your vote? ` and remove it on yes; with no vote it sends nothing.

#### Scenario: Single choice from the question line
- **WHEN** the user presses `Q` on a single-choice poll's question line and picks `2. Sushi`
- **THEN** a response with selections `["b"]` is sent

#### Scenario: Multiple choice
- **WHEN** a poll allows 2 selections and the user enters `1. Pizza,3. Tacos`
- **THEN** a response with selections `["a", "c"]` is sent

#### Scenario: Too many entered
- **WHEN** a poll allows 2 selections and the user enters three answers
- **THEN** `You can choose at most 2 answers` is shown and nothing is sent

#### Scenario: Empty input removes a vote
- **WHEN** the user has a vote, enters nothing and answers yes to `Remove your vote? `
- **THEN** a response with selections `[]` is sent

### Requirement: Poll response content
A vote SHALL be sent as `m.poll.response` with `m.relates_to` `{rel_type: m.reference, event_id: <poll id>}` and the full new selection list as `m.selections`. The response SHALL be shown at once and the synced copy SHALL not count twice (see Local vote record). On failure `Error sending vote: <error>` SHALL be shown.

#### Scenario: Own vote shown at once
- **WHEN** a vote for `b` is sent and the server answers with event id `$v`
- **THEN** the poll shows `(•)` on `b` before the next sync, and when `$v` arrives by sync the user still counts as one voter

#### Scenario: Send failure
- **WHEN** sending the response fails with `M_FORBIDDEN`
- **THEN** an error starting with `Error sending vote: ` is shown and the poll shows the user's previous vote again

### Requirement: Voting refusals
The vote command SHALL refuse with `This poll has ended` on a closed poll and with `You do not have permission to vote in this room` when the user may not send `m.poll.response` (see `room-permissions`). Nothing is sent in either case.

#### Scenario: Ended poll
- **WHEN** the user presses `RET` on an answer of a closed poll
- **THEN** `This poll has ended` is shown and nothing is sent

#### Scenario: Not allowed
- **WHEN** `events["m.poll.response"]` is 50 and the user has level 0
- **THEN** `Q` shows `You do not have permission to vote in this room`

### Requirement: Ending a poll
The *Message* group of the room command menu SHALL have `M-q` "End poll", running a named interactive command. On an open poll at point that the user may end, it asks `End this poll? ` and on yes sends `m.poll.end` with an `m.reference` relation to the poll and an `m.text` fallback. On success the end is recorded at once as a local record; it never replaces the timestamp of a synced copy recorded already, and the synced copy replaces it.

#### Scenario: End a poll
- **WHEN** the user presses `M M-q` on their own open poll whose top answer is `Pizza` and answers yes
- **THEN** `m.poll.end` is sent with `m.text` `[{body: "The poll has ended. Top answer: Pizza"}]` and the poll shows `Ended` before the next sync

#### Scenario: Fallback text variants
- **WHEN** the poll ends with a tie between `Pizza` and `Sushi`, or with no votes
- **THEN** the fallback reads `The poll has ended. Top answers: Pizza, Sushi`, or `The poll has ended. No votes were cast.`

#### Scenario: Declined
- **WHEN** the user answers no to `End this poll? `
- **THEN** nothing is sent

### Requirement: Ending a poll refusals
Ending SHALL need the user to be the poll's sender or allowed to redact the sender's messages, and allowed to send `m.poll.end`. Otherwise it shows `Only the poll's creator or a moderator can end this poll` or `You do not have permission to end polls in this room`. A closed poll shows `This poll has already ended`, a non-poll `No poll under the cursor`.

#### Scenario: Someone else's poll
- **WHEN** a level 0 user runs the end command on `@bob:s`'s poll in a room where `redact` is 50
- **THEN** `Only the poll's creator or a moderator can end this poll` is shown and nothing is sent

#### Scenario: Already ended
- **WHEN** the end command runs on a closed poll
- **THEN** `This poll has already ended` is shown

### Requirement: End poll entry is inapt off an endable poll
The `M-q` entry of the room command menu SHALL be inapt unless point, when the menu opened, was on an open poll that the user may end.

#### Scenario: Menu on a plain message
- **WHEN** the user presses `M` on a plain message
- **THEN** the `M-q` "End poll" entry is inapt

#### Scenario: Menu on own open poll
- **WHEN** the user presses `M` on their own open poll
- **THEN** the `M-q` "End poll" entry is available

### Requirement: Polls cannot be edited or forwarded
`neoment-room-edit` on a poll SHALL show `Polls cannot be edited`, and `neoment-room-forward` on a poll SHALL show `Polls cannot be forwarded`. Neither opens a compose buffer or sends anything.

#### Scenario: Edit own poll
- **WHEN** the user presses `e` on their own poll
- **THEN** `Polls cannot be edited` is shown

#### Scenario: Forward a poll
- **WHEN** the user presses `w` on a poll
- **THEN** `Polls cannot be forwarded` is shown and no room is asked for

### Requirement: Completion entries must match an answer
In the vote completion, an entry is matched by its whole label, else by its number `<n>.`; a part of the label matched just before it (an answer text holding the separator) is skipped. Any other entry SHALL be refused with `No answer matches "<entry>"`, and nothing is sent.

#### Scenario: Unmatched entry
- **WHEN** a poll allows 2 selections and the user enters `1. Pizza,Burger`
- **THEN** `No answer matches "Burger"` is shown and nothing is sent

### Requirement: Local vote record
When a vote is sent, the response SHALL be recorded on the poll at once as a local record under its transaction id, later than the user's other responses, and the buffers refreshed, so the next vote builds on it. On success the record SHALL take the event id, or be dropped when the synced copy is recorded already. On failure the record SHALL be removed and the buffers refreshed.

#### Scenario: Quick toggles
- **WHEN** a poll allows 3 selections, the user has no vote and presses `RET` on `b` and then on `c` before the server answers
- **THEN** responses with `["b"]` and then `["b", "c"]` are sent

#### Scenario: Synced copy first
- **WHEN** the copy of the user's vote arrives by sync before the server answers its send
- **THEN** the vote is recorded once, with the server's timestamp

### Requirement: Composing in an encrypted room
In a room known to be encrypted, `RET`, `r`, `y`, `t`, `e`, `S`, `u` and `U` SHALL work as in any other room when the helper is ready, and else show the reason of matrix-encryption "Encryption not ready", ask for nothing and send nothing. `e` and `y` on a message with an attachment that is not encrypted SHALL show the refusal of "No plaintext in encrypted rooms" instead. `t` on a thread message SHALL always open the thread. Without permission to post, the permission error SHALL be shown instead.

#### Scenario: New message
- **WHEN** the user presses `RET` in an encrypted room and the helper is ready
- **THEN** a compose buffer opens

#### Scenario: Reply to an encrypted message
- **WHEN** the user presses `r` on a decrypted message or on a placeholder in an encrypted room and the helper is ready
- **THEN** a compose buffer for a reply to it opens

#### Scenario: Encryption off
- **WHEN** the user presses `RET` in an encrypted room and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown and no compose buffer opens

#### Scenario: Sticker
- **WHEN** the user presses `S` in an encrypted room, picks a sticker and the helper is ready
- **THEN** the sticker is sent encrypted

#### Scenario: Sticker without a helper
- **WHEN** the user presses `S` in an encrypted room and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown and no sticker is asked for

#### Scenario: Edit the caption of a file
- **WHEN** the user presses `e` on their own message with an unencrypted image in an encrypted room
- **THEN** `This room is encrypted, but the file of this message is not` is shown and no compose buffer opens

#### Scenario: Read a thread
- **WHEN** the user presses `t` on a placeholder that has thread replies
- **THEN** its thread buffer opens

#### Scenario: Upload
- **WHEN** the user presses `u` in an encrypted room and the helper is ready
- **THEN** a file is asked for

### Requirement: Reacting in an encrypted room
In a room known to be encrypted, adding a reaction SHALL send it encrypted when the helper is ready, and else show the reason of matrix-encryption "Encryption not ready" and send nothing; when the message has no reaction of the user, `a` and `A` SHALL then refuse without asking. Removing the user's own reaction SHALL work with and without a helper, by a redaction that is not encrypted.

#### Scenario: Add a reaction
- **WHEN** the user presses `a` on a message without own reactions in an encrypted room, picks 👍 and the helper is ready
- **THEN** the reaction is sent encrypted, and its bubble shows once the event arrives through sync

#### Scenario: Add a reaction without a helper
- **WHEN** the user presses `a` on such a message and encryption is off
- **THEN** `This room is encrypted and encryption is off` is shown and no emoji is asked for

#### Scenario: Remove a reaction
- **WHEN** the user presses `RET` on the bubble of their own reaction in an encrypted room
- **THEN** the reaction is redacted, also when encryption is off

### Requirement: Poll commands in an encrypted room
In a room known to be encrypted, voting in a poll and ending one SHALL work as in any other room when the helper is ready, and send the event encrypted. Else they SHALL show the reason of matrix-encryption "Encryption not ready", ask for nothing, send nothing and leave the poll unchanged, and the end poll entry of the room command menu SHALL be inapt.

#### Scenario: Vote
- **WHEN** the user presses `RET` on a poll answer in an encrypted room and the helper is ready
- **THEN** the vote shows at once and is sent encrypted

#### Scenario: Failed vote
- **WHEN** the encryption of a vote fails
- **THEN** an error starting with `Error sending vote: ` is shown and the poll shows the user's previous vote again

#### Scenario: End
- **WHEN** the user ends their own poll in an encrypted room and confirms, and the helper is ready
- **THEN** the end is sent encrypted and the poll shows `Ended`

#### Scenario: Without a helper
- **WHEN** encryption is off and the user presses `RET` on a poll answer in an encrypted room
- **THEN** `This room is encrypted and encryption is off` is shown and the vote does not change

### Requirement: Forwarding to an encrypted room
The forward prompt SHALL offer encrypted rooms. A text message, or one with an encrypted attachment, forwarded to one SHALL be sent encrypted. For a message with an attachment that is not encrypted, or when the helper is not ready, choosing a room known to be encrypted SHALL show the refusal, send nothing and stay in the current room.

#### Scenario: Forward to an encrypted room
- **WHEN** the user forwards a text message and picks an encrypted room, with a ready helper
- **THEN** its text is sent there encrypted

#### Scenario: Forward an attachment to an encrypted room
- **WHEN** the user forwards an unencrypted image and picks an encrypted room
- **THEN** `This room is encrypted, but the file of this message is not` is shown, no message is added there and the room is not opened

### Requirement: Editing and forwarding encrypted messages
`e` on the user's own decrypted message SHALL edit it as any other message. `e` SHALL show `Encrypted messages cannot be edited` on the user's own placeholder, and on their message that has decrypted parts or an encrypted attachment when its room is not known to be encrypted. `w` on a placeholder SHALL show `Encrypted messages cannot be forwarded`. These refusals SHALL NOT open a buffer, ask for a room or send anything.

#### Scenario: Edit own placeholder
- **WHEN** the user presses `e` on a placeholder they sent from another client
- **THEN** `Encrypted messages cannot be edited` is shown

#### Scenario: Forward a placeholder
- **WHEN** the user presses `w` on a placeholder
- **THEN** `Encrypted messages cannot be forwarded` is shown and no room is asked for

#### Scenario: Edit own decrypted message
- **WHEN** the user presses `e` on a decrypted text message they sent, in an encrypted room with a ready helper
- **THEN** a compose buffer with its text opens, and sending it sends an encrypted edit

#### Scenario: Room not known to be encrypted
- **WHEN** the user presses `e` on their decrypted message in a room of unknown encryption
- **THEN** `Encrypted messages cannot be edited` is shown and no buffer opens

#### Scenario: Forward a decrypted message
- **WHEN** the user presses `w` on a decrypted text message and picks an unencrypted room
- **THEN** its text is sent there

### Requirement: Report a placeholder
Reporting a placeholder SHALL report the encrypted event, and the confirmation SHALL name its sender without quoting the placeholder text.

#### Scenario: Report
- **WHEN** the user presses `!` on Bob's placeholder
- **THEN** the confirmation asks to report the message from Bob, with no message text

### Requirement: Raw event of a decrypted message
On a decrypted message, `V` SHALL show the encrypted event as the server sent it and, below it, after the line `// Decrypted by Neoment, not part of the event on the server`, the decrypted type and content.

#### Scenario: Decrypted event
- **WHEN** the user presses `V` on a decrypted message
- **THEN** the buffer shows the event of type `m.room.encrypted` with its ciphertext, then that line, then the decrypted type and content

### Requirement: Encrypted attachments sent again
Editing the caption of the user's own message with an encrypted attachment in a room known to be encrypted, and forwarding one to such a room, SHALL send the same `file` object encrypted, without a new upload, and keep the `info` as for a plain attachment. A thumbnail SHALL be left out when it is encrypted and its file is not, or the other way round.

#### Scenario: Forward an encrypted image
- **WHEN** the user presses `w` on a message with an encrypted image and picks another encrypted room, with a ready helper
- **THEN** the image is sent there encrypted, with the same `file` object and no upload, and that room opens

#### Scenario: Edit a message with an encrypted attachment
- **WHEN** the user presses `e` on their own message with the encrypted image `a.png` in an encrypted room, and sends the caption `new`
- **THEN** the edit is sent encrypted, its `m.new_content` has `body` `new` and the same `file` object, and the image is still shown

#### Scenario: Plain video with an encrypted thumbnail
- **WHEN** a plain video with an encrypted thumbnail is forwarded
- **THEN** the sent `info` has no `thumbnail_url` and no `thumbnail_info`

#### Scenario: Encrypted video with an encrypted thumbnail
- **WHEN** the caption of an encrypted video with an encrypted thumbnail is edited
- **THEN** the sent `info` has `thumbnail_file` and the size, dimensions and duration of the video

### Requirement: Encrypted attachments stay in encrypted rooms
When the room chosen for `w` on an encrypted attachment is not known to be encrypted, `This file is encrypted and can only be forwarded to an encrypted room` SHALL be shown, nothing SHALL be sent and the user SHALL stay in the current room. Neither the key of a file nor the URL of its ciphertext SHALL be sent to a room in plaintext.

#### Scenario: Forward to a room that is not encrypted
- **WHEN** the user presses `w` on a message with an encrypted image and picks a room that is unencrypted or of unknown encryption
- **THEN** `This file is encrypted and can only be forwarded to an encrypted room` is shown and nothing is sent

### Requirement: Locations cannot be forwarded
`w` on a location message SHALL show `Location messages cannot be forwarded`, whether the room is encrypted or not. It SHALL NOT ask for a room or send anything, since only the text would arrive, without the coordinates.

#### Scenario: Forward a location
- **WHEN** the user presses `w` on a location message
- **THEN** `Location messages cannot be forwarded` is shown, no room is asked for and nothing is sent
