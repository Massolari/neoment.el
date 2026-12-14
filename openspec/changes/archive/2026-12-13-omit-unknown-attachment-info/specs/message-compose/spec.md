## MODIFIED Requirements

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the attachment type when it is `image`, `video`, `audio` or `file`, else from the mimetype (`image/*`, `video/*`, `audio/*`, else `m.file`). The content has `filename` (see Attachment filename), the mxc `url` and `info`. `info` SHALL have `mimetype` only when it is a string and `size` only when it is a non-negative integer, never `null`, plus `w`, `h`, `duration`, `thumbnail_url` and `thumbnail_info` only when present. When `info` would have no keys, the content SHALL have no `info` key. The typed text is the caption; when blank, `body` SHALL be the filename (or `attachment`), with no `format` or `formatted_body`.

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

#### Scenario: Unknown size is left out
- **WHEN** the attachment has mimetype `application/pdf` and no size, or a size that is not a non-negative integer
- **THEN** `info` is `{mimetype:"application/pdf"}` and the sent JSON does not contain `"size"`

#### Scenario: Unknown mimetype is left out
- **WHEN** the attachment has size 10 and no mimetype, or a mimetype that is not a string
- **THEN** `info` is `{size:10}` and the sent JSON does not contain `"mimetype"`

#### Scenario: Attachment with no known info
- **WHEN** the attachment has only an mxc url, with no mimetype, size, dimensions, duration or thumbnail
- **THEN** the content has no `info` key and the sent JSON does not contain `null`

### Requirement: Edit with an attachment
An edit that carries an attachment SHALL put in `m.new_content` the caption content with the attachment's `msgtype` (as for an attachment message), `filename` (only when present), `url` and `info` built as in "Attachment message", so an unknown `mimetype` or `size` is left out rather than `null`. The outer content SHALL stay the text fallback of an edit: `msgtype` `m.text`, `body` `"* "`+caption, the top-level `m.mentions` and the `m.replace` relation, without `filename`, `url` or `info`.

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
