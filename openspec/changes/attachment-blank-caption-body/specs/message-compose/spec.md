# Spec Delta

## MODIFIED Requirements

### Requirement: Attachment message
With an attachment, `msgtype` SHALL come from the mimetype (`image/*` → `m.image`, `video/*` → `m.video`, `audio/*` → `m.audio`, otherwise `m.file`). It includes `filename`, `url` (mxc) and `info {mimetype, size}`. The typed text is the body (caption). When the caption is blank (empty or only whitespace), `body` SHALL be the attachment's filename (or `attachment` when it has no non-empty filename) and the content SHALL have no `format` or `formatted_body`.

#### Scenario: PDF upload
- **WHEN** the attachment mimetype is `application/pdf`
- **THEN** `msgtype` is `m.file`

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

## ADDED Requirements

### Requirement: Edit with an attachment and a blank caption
An edit that carries an attachment and has a blank caption SHALL use the attachment's filename (or `attachment` when it has no non-empty filename) as the caption, both as `m.new_content.body` and in the outer fallback `body` `"* "`+caption, and `m.new_content` SHALL have no `format` or `formatted_body`.

#### Scenario: Edit with a blank caption
- **WHEN** a message is edited to a blank caption with the attachment `r.pdf`
- **THEN** `m.new_content` has `body` `r.pdf` and no `format` or `formatted_body`, and the outer content has `body` `* r.pdf`
