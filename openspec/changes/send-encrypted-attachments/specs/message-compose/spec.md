# Spec Delta

## MODIFIED Requirements

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the attachment type when it is `image`, `video`, `audio` or `file`, else from the mimetype (`image/*`, `video/*`, `audio/*`, else `m.file`). The content has `filename` (see Attachment filename), the mxc `url`, or for an encrypted attachment the `file` object with that URL, never both, and `info` (see Attachment info). The typed text is the caption; when blank, `body` SHALL be the filename (or `attachment`), with no `format` or `formatted_body`.

#### Scenario: PDF upload
- **WHEN** the attachment mimetype is `application/pdf`
- **THEN** `msgtype` is `m.file`

#### Scenario: Type wins over a missing mimetype
- **WHEN** the attachment has type `image` and no mimetype
- **THEN** `msgtype` is `m.image`

#### Scenario: Type wins over a conflicting mimetype
- **WHEN** the attachment has type `file` and mimetype `image/png`
- **THEN** `msgtype` is `m.file`

#### Scenario: Unknown type falls back to the mimetype
- **WHEN** the attachment has no type, or a type outside `image`, `video`, `audio` and `file`, and mimetype `video/mp4`
- **THEN** `msgtype` is `m.video`

#### Scenario: Attachment sent without a caption
- **WHEN** the user sends the attachment `a.png` (`image/png`) from an empty compose buffer
- **THEN** the content has `msgtype` `m.image`, `body` `a.png`, `filename` `a.png`, and no `format` or `formatted_body`

#### Scenario: Whitespace-only caption counts as blank
- **WHEN** the user sends the attachment `r.pdf` with a caption made only of spaces and newlines
- **THEN** the content has `body` `r.pdf` and no `format` or `formatted_body`

#### Scenario: Attachment with a caption
- **WHEN** the user sends the attachment `a.png` with the caption `look **here**`
- **THEN** the content has `body` `look **here**`, `format` `org.matrix.custom.html` and a `formatted_body` with the HTML of the caption

#### Scenario: Attachment without a filename
- **WHEN** a message with an attachment that has no filename and a blank body is forwarded
- **THEN** the content has `body` `attachment` and no `format` or `formatted_body`

#### Scenario: Encrypted attachment
- **WHEN** the user sends the encrypted upload of `a.png` (`mxc://s/enc`)
- **THEN** the content has no `url`, and its `file` has `url` `mxc://s/enc`, `v` `v2`, and the `key`, `iv` and `hashes` that decrypt the uploaded file

### Requirement: Attachment info
The `info` of an attachment message SHALL have `mimetype` only when it is a string and `size` only when it is a non-negative integer, never `null`, plus `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` only when present. An encrypted thumbnail SHALL be sent as `thumbnail_file` instead of `thumbnail_url`. For an encrypted attachment, `mimetype` and `size` SHALL be those of the original file. When `info` would have no keys, the content SHALL have no `info` key.

#### Scenario: Uploaded file has only mimetype and size
- **WHEN** the user sends a freshly uploaded attachment
- **THEN** `info` has exactly the keys `mimetype` and `size`

#### Scenario: Attachment with dimensions and a thumbnail
- **WHEN** the attachment has width 640, height 480, duration 5000 and a thumbnail `mxc://s/t` of 320x240 `image/jpeg`
- **THEN** `info` has `w` 640, `h` 480, `duration` 5000, `thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:320, h:240, mimetype:"image/jpeg"}`

#### Scenario: Unknown size is left out
- **WHEN** the attachment has mimetype `application/pdf` and no size, or a size that is not a non-negative integer
- **THEN** `info` is `{mimetype:"application/pdf"}` and the sent JSON does not contain `"size"`

#### Scenario: Unknown mimetype is left out
- **WHEN** the attachment has size 10 and no mimetype, or a mimetype that is not a string
- **THEN** `info` is `{size:10}` and the sent JSON does not contain `"mimetype"`

#### Scenario: Attachment with no known info
- **WHEN** the attachment has only an mxc url, with no mimetype, size, dimensions, duration or thumbnail
- **THEN** the content has no `info` key and the sent JSON does not contain `null`

#### Scenario: Encrypted upload
- **WHEN** the user sends the encrypted upload of a 2048-byte PNG
- **THEN** `info` is `{mimetype:"image/png", size:2048}`

#### Scenario: Encrypted thumbnail
- **WHEN** an encrypted video with an encrypted thumbnail is sent again
- **THEN** `info` has `thumbnail_file` with the URL and key of the thumbnail, `thumbnail_info`, and no `thumbnail_url`

### Requirement: Edit with an attachment
An edit that carries an attachment SHALL put in `m.new_content` the caption content with the attachment's `msgtype` (as for an attachment message), `filename` (only when present), `url` or `file`, and `info` built as in "Attachment info". The outer content SHALL stay the text fallback of an edit: `msgtype` `m.text`, `body` `"* "`+caption, the top-level `m.mentions` and the `m.replace` relation, without `filename`, `url`, `file` or `info`.

#### Scenario: Edit replaces the attachment
- **WHEN** a message is edited to the caption `new caption` with the attachment `r.pdf` (`mxc://s/f`, `application/pdf`, size 10)
- **THEN** `m.new_content` has `msgtype` `m.file`, `body` `new caption`, `filename` `r.pdf`, `url` `mxc://s/f` and `info` `{mimetype:"application/pdf", size:10}`

#### Scenario: Outer content is a text fallback
- **WHEN** a message is edited to the caption `new caption` with an `image/png` attachment
- **THEN** the outer content has `msgtype` `m.text`, `body` `* new caption`, `m.relates_to` `{rel_type:"m.replace", event_id:<edited id>}`, and no `filename`, `url` or `info`

#### Scenario: Received by neoment
- **WHEN** neoment receives such an edit of a message it shows
- **THEN** the message shows the new caption and the new attachment

#### Scenario: Attachment without mimetype or size
- **WHEN** a message is edited with an attachment that has no type, mimetype or size
- **THEN** `m.new_content` has `msgtype` `m.file` and no `info` key, and the content serializes to JSON without `null`

#### Scenario: Edit keeps the optional info
- **WHEN** a message is edited with a video attachment that has width 1280, height 720, duration 5000 and a thumbnail `mxc://s/t`
- **THEN** `m.new_content.info` has `w` 1280, `h` 720, `duration` 5000 and `thumbnail_url` `mxc://s/t`, plus `mimetype` and `size` when the attachment has them

#### Scenario: Edit with an encrypted attachment
- **WHEN** a message is edited to the caption `new caption` with an encrypted attachment
- **THEN** `m.new_content` has its `file` object and no `url`, and the outer content has neither

### Requirement: Send a failed message again
Sending a failed message again SHALL send the same content, in an encrypted room encrypted again, with the same transaction id, so that a server that had received it does not create a second event, and mark it as being sent again. When the user can no longer send `m.room.message` in the room, it SHALL show `You do not have permission to post to this room` and keep the failed message. In an encrypted room it SHALL be refused as in "Send key in an encrypted room", keeping it.

#### Scenario: Answer lost
- **WHEN** a send of `hello` times out and the user sends it again
- **THEN** both requests have the same URL, transaction id included, and the same content

#### Scenario: Reply with an attachment
- **WHEN** a reply in a thread with the attachment `a.png` failed and the user sends it again
- **THEN** it is sent with the same body, reply target, thread and attachment, without a new upload

#### Scenario: Same text in two messages
- **WHEN** the user sends `ok` twice as two messages
- **THEN** the two requests have different transaction ids

#### Scenario: Room is encrypted
- **WHEN** a message with an unencrypted attachment failed because its room turned out to be encrypted and the user presses `y` on it
- **THEN** the refusal is shown, nothing is sent, and the message stays in the timeline as not sent

#### Scenario: Encrypted attachment
- **WHEN** sending an encrypted attachment failed and the user presses `y` on it with a ready helper
- **THEN** the same `file` object is sent encrypted with the same transaction id, without a new upload

#### Scenario: Answer lost in an encrypted room
- **WHEN** the send of the encrypted `hello` times out and the user presses `y` on it
- **THEN** both requests have the same URL, transaction id included, and neither holds `hello`

#### Scenario: Room encrypted after the failure
- **WHEN** `hello` failed with a network error in an unencrypted room, the room is then encrypted, and the user presses `y` on it with a ready helper
- **THEN** it is sent encrypted

### Requirement: Send key in an encrypted room
In a room known to be encrypted, `C-c C-c` SHALL send a message or an edit, also with an encrypted attachment, as in any other room. For an attachment that is not encrypted, or when the helper is not ready, it SHALL show the refusal of matrix-encryption "No plaintext in encrypted rooms" or "Encryption not ready", send nothing, show no local echo, and keep the buffer open and editable with its text, reply or edited message, thread and attachment.

#### Scenario: Room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for a new message, the room then became encrypted, the helper is ready, and they press `C-c C-c`
- **THEN** the compose buffer closes and `hello` is sent encrypted

#### Scenario: Edit in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for an edit, the room then became encrypted, and they press `C-c C-c`
- **THEN** the edit is sent encrypted, and the compose buffer closes when the server confirmed it

#### Scenario: Failed edit
- **WHEN** encrypting an edit fails
- **THEN** the reason is shown, nothing is sent in plaintext, and the compose buffer is editable with its text, for sending it again

#### Scenario: Attachment in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer with an attachment that was uploaded unencrypted, the room then became encrypted, and they press `C-c C-c`
- **THEN** `This room is encrypted, but the file of this message is not` is shown, nothing is sent, no local echo is shown, and the compose buffer stays open and editable containing `hello`

#### Scenario: Helper stopped while composing
- **WHEN** encryption is turned off while the user writes `hello` in an encrypted room, and they press `C-c C-c`
- **THEN** `This room is encrypted and encryption is off` is shown and the buffer stays open with `hello`

#### Scenario: Encrypted attachment
- **WHEN** the user presses `C-c C-c` in a compose buffer with an encrypted attachment and the caption `look`
- **THEN** the buffer closes, the attachment with its caption is shown in the timeline as being sent, and it is sent encrypted
