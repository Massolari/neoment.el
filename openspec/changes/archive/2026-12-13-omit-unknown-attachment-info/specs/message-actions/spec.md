## MODIFIED Requirements

### Requirement: Forward
`w` SHALL prompt `Forward to room: ` and send the message's content (markdown, from HTML when present) and its attachment (same `mxc_url`, no re-upload) to the chosen room, then show `Message forwarded to <room>` and open that room. The attachment keeps its type, so `msgtype` matches the original kind (a sticker becomes `m.image`). `filename` follows "Forwarded attachment filename"; `info` follows "Attachment info sent again". The caption follows "Forward without a caption".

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

### Requirement: Forwarding ignores stale attachment info
When a message is forwarded, its saved attachment `mimetype` SHALL be sent only when a string and its `size` only when a non-negative integer; otherwise that key is left out of `info`, never sent as `null`. Its `filename` SHALL be sent only when a non-empty string; otherwise "Forwarded attachment filename" applies (a file-name body replaces it, else none is sent). A mimetype that is not a string SHALL give `m.file` when the type gives no msgtype. Forwarding SHALL never signal an error because of such values.

#### Scenario: Forwarding a message saved with malformed info
- **WHEN** the user forwards a message whose saved attachment has type `file`, mimetype `3` and size `"5"`, with mxc url `mxc://s/pic`
- **THEN** the forwarded message has msgtype `m.file`, url `mxc://s/pic`, no `info` key and no `null` in the sent JSON, and no error is signaled

#### Scenario: Forwarding a message saved with a malformed filename
- **WHEN** the user forwards a message whose saved attachment has filename `5` and whose body does not look like a file name
- **THEN** the forwarded content has no `filename` key and no error is signaled

#### Scenario: Malformed filename replaced by a file-name body
- **WHEN** the user forwards an image message whose saved attachment has filename `5`, mimetype `image/png`, and whose body is `pic.png`
- **THEN** the forwarded content has `filename` `pic.png` and no error is signaled

### Requirement: Attachment info sent again
When an attachment shown in the timeline is sent again, by an edit or a forward, its `info` SHALL keep `mimetype` only when it is a string and `size` only when it is a non-negative integer; otherwise each is left out, never sent as `null`. It SHALL also keep `w` and `h` when positive integers, `duration` when a non-negative integer, and `thumbnail_url` when the thumbnail has an mxc url, with `thumbnail_info` holding its valid `w`, `h` and `mimetype`. Other values SHALL be left out, never signal an error. When nothing is kept, the content SHALL have no `info` key.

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
