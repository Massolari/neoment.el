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
With an attachment, `msgtype` SHALL come from the attachment type when it is `image`, `video`, `audio` or `file` (→ `m.image`, `m.video`, `m.audio`, `m.file`), and otherwise from the mimetype (`image/*` → `m.image`, `video/*` → `m.video`, `audio/*` → `m.audio`, otherwise `m.file`). It includes `filename` (see Attachment filename), `url` (mxc) and `info {mimetype, size}`. `info` SHALL also include `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` when the attachment has them, and leave them out otherwise. The typed text is the body (caption). When the caption is blank (empty or only whitespace), `body` SHALL be the attachment's filename (or `attachment` when it has no non-blank filename) and the content SHALL have no `format` or `formatted_body`.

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

## ADDED Requirements

### Requirement: Edit of an attachment with a cleared caption
When the user clears the prefilled caption of an edit that carries an attachment, the edit SHALL keep the attachment and use its filename as the body, as for any blank caption (see "Edit with an attachment and a blank caption").

#### Scenario: Remove a caption
- **WHEN** the user edits their attachment message `a.png` with caption `old`, deletes all the text and sends
- **THEN** `m.new_content` has `msgtype` `m.image`, `body` `a.png`, `filename` `a.png`, the original `url`, and no `format` or `formatted_body`, and the outer content has `body` `* a.png`
