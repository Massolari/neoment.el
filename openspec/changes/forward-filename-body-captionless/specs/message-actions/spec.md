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

#### Scenario: Forward image keeps its thumbnail
- **WHEN** the user forwards an image message whose event had `info.thumbnail_url` `mxc://s/t` and `thumbnail_info` `{w:64, h:48, mimetype:"image/png"}`
- **THEN** the forwarded content's `info` has that `thumbnail_url` and `thumbnail_info`

## ADDED Requirements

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
