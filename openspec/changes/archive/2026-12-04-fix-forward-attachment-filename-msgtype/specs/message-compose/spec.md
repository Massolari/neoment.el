## MODIFIED Requirements

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the attachment type when it is `image`, `video`, `audio` or `file` (→ `m.image`, `m.video`, `m.audio`, `m.file`), and otherwise from the mimetype (`image/*` → `m.image`, `video/*` → `m.video`, `audio/*` → `m.audio`, otherwise `m.file`). It includes `filename` (see Attachment filename), `url` (mxc) and `info {mimetype, size}`. The typed text is the body (caption).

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

### Requirement: Edit with an attachment
An edit that carries an attachment SHALL put the attachment's `msgtype` (from its type or mimetype, as for an attachment message), `filename` (only when present, see Attachment filename), `url` and `info {mimetype, size}` inside `m.new_content`, with the caption content. The outer content SHALL stay the text fallback of an edit: `msgtype` `m.text`, `body` `"* "`+caption, the top-level `m.mentions` and the `m.replace` relation, without `filename`, `url` or `info`.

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

## ADDED Requirements

### Requirement: Attachment filename
An attachment message, or the `m.new_content` of an edit with an attachment, SHALL include `filename` only when the attachment's filename is a non-empty string. Otherwise the `filename` key SHALL be absent, never null or an empty object.

#### Scenario: No filename
- **WHEN** the attachment has no filename (absent, nil, empty, or not a string)
- **THEN** the content has no `filename` key, and its JSON never contains `"filename":{}`
