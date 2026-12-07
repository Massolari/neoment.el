## MODIFIED Requirements

### Requirement: Initial content
Edit mode SHALL prefill the message `content` (non-empty lines) with point at the end. When the edit carries an attachment whose filename equals the message `content`, the content is not a caption and the buffer SHALL start empty. Other modes start empty and focused. The buffer SHALL have markdown highlighting.

#### Scenario: Edit prefill
- **WHEN** the user edits a message with content `hello\nworld`
- **THEN** the compose buffer contains those two lines and point is at the end

#### Scenario: Edit of an attachment with a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `nice view`
- **THEN** the compose buffer contains `nice view`

#### Scenario: Edit of an attachment without a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `a.png`
- **THEN** the compose buffer is empty

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the attachment type when it is `image`, `video`, `audio` or `file`, else from the mimetype (`image/*`, `video/*`, `audio/*`, else `m.file`). The content has `filename` (see Attachment filename), the mxc `url` and `info {mimetype, size}`, plus `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` only when present. The typed text is the caption; when blank, `body` SHALL be the filename (or `attachment`), with no `format` or `formatted_body`.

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

#### Scenario: Uploaded file has only mimetype and size
- **WHEN** the user sends a freshly uploaded attachment
- **THEN** `info` has exactly the keys `mimetype` and `size`

#### Scenario: Attachment with dimensions and a thumbnail
- **WHEN** the attachment has width 640, height 480, duration 5000 and a thumbnail `mxc://s/t` of 320x240 `image/jpeg`
- **THEN** `info` has `w` 640, `h` 480, `duration` 5000, `thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:320, h:240, mimetype:"image/jpeg"}`

### Requirement: Edit with an attachment
An edit that carries an attachment SHALL put in `m.new_content` the caption content with the attachment's `msgtype` (as for an attachment message), `filename` (only when present), `url` and `info`: `mimetype` and `size`, plus the optional fields of "Attachment message" when present. The outer content SHALL stay the text fallback of an edit: `msgtype` `m.text`, `body` `"* "`+caption, the top-level `m.mentions` and the `m.replace` relation, without `filename`, `url` or `info`.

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
- **THEN** `m.new_content` has `msgtype` `m.file` and `info` with `mimetype` and `size` null, and the content serializes to JSON

#### Scenario: Edit keeps the optional info
- **WHEN** a message is edited with a video attachment that has width 1280, height 720, duration 5000 and a thumbnail `mxc://s/t`
- **THEN** `m.new_content.info` has `mimetype`, `size`, `w` 1280, `h` 720, `duration` 5000 and `thumbnail_url` `mxc://s/t`

## ADDED Requirements

### Requirement: Edit of an attachment with a cleared caption
When the user clears the prefilled caption of an edit that carries an attachment, the edit SHALL keep the attachment and use its filename as the body, as for any blank caption (see "Edit with an attachment and a blank caption").

#### Scenario: Remove a caption
- **WHEN** the user edits their attachment message `a.png` with caption `old`, deletes all the text and sends
- **THEN** `m.new_content` has `msgtype` `m.image`, `body` `a.png`, `filename` `a.png`, the original `url`, and no `format` or `formatted_body`, and the outer content has `body` `* a.png`
