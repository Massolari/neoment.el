## MODIFIED Requirements

### Requirement: Edit and reply entry
`e` SHALL open the compose buffer in edit mode, only for the user's own messages; otherwise it shows `You can only edit your own messages`. On the user's own location message, `e` SHALL show `Location messages cannot be edited` and open nothing. `r` SHALL open compose in reply mode. `RET` SHALL open compose for a new message, which goes to the thread when used in a thread buffer.

#### Scenario: Edit someone else's message
- **WHEN** the user presses `e` on Bob's message
- **THEN** `You can only edit your own messages` is shown

#### Scenario: Edit own location message
- **WHEN** the user presses `e` on their own location message
- **THEN** `Location messages cannot be edited` is shown and no compose buffer opens

### Requirement: Forward
`w` SHALL prompt `Forward to room: ` and send the message's content (markdown, from HTML when present) and its attachment (same `mxc_url`, no re-upload) to the chosen room, then show `Message forwarded to <room>` and open that room. The attachment keeps its type, so `msgtype` matches the original kind (a sticker becomes `m.image`). `filename` is sent only when the original has a non-empty string one; `info` follows "Attachment info sent again".

#### Scenario: Forward image
- **WHEN** an image message is forwarded
- **THEN** the new event reuses the original `mxc://` URL

#### Scenario: Forward image without mimetype
- **WHEN** the user forwards an image message, or a sticker, whose event had no `info.mimetype`
- **THEN** the forwarded message has msgtype `m.image`

#### Scenario: Forward attachment without filename
- **WHEN** the user forwards an attachment message whose event had no `filename`
- **THEN** the forwarded content has no `filename` key, and the sent JSON does not contain `"filename":{}`

#### Scenario: Forward image keeps its dimensions
- **WHEN** the user forwards an image message whose event had `info` `{mimetype:"image/png", size:10, w:640, h:480}`
- **THEN** the forwarded content's `info` has `w` 640 and `h` 480

#### Scenario: Forward image keeps its thumbnail
- **WHEN** the user forwards an image message whose event had `info.thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:64, h:48, mimetype:"image/png"}`
- **THEN** the forwarded content's `info` has that `thumbnail_url` and `thumbnail_info`

## ADDED Requirements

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
When an attachment shown in the timeline is sent again, by an edit or a forward, its `info` SHALL keep `mimetype` only when it is a string and `size` only when it is a non-negative integer, else each is null. It SHALL also keep `w` and `h` when positive integers, `duration` when a non-negative integer, and `thumbnail_url` when the thumbnail has an mxc url, with `thumbnail_info` holding its valid `w`, `h` and `mimetype`. Other values SHALL be left out, never signal an error.

#### Scenario: Video keeps its size, duration and thumbnail
- **WHEN** a video message with `info` `{mimetype:"video/mp4", size:100, duration:5000, w:1280, h:720, thumbnail_url:"mxc://s/t", thumbnail_info:{w:320, h:240, mimetype:"image/jpeg"}}` is edited or forwarded
- **THEN** the sent `info` has `w` 1280, `h` 720, `duration` 5000, `thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:320, h:240, mimetype:"image/jpeg"}`

#### Scenario: Saved attachment with malformed extra info
- **WHEN** a message whose saved image attachment has width `"640"` and duration `-1` is edited or forwarded
- **THEN** the sent `info` has no `w` and no `duration`, and no error is signaled

#### Scenario: Attachment without extra info
- **WHEN** a file message with no `w`, `h`, `duration` or thumbnail is edited or forwarded
- **THEN** the sent `info` has only `mimetype` and `size`
