## MODIFIED Requirements

### Requirement: Forward
`w` SHALL prompt `Forward to room: ` and send the message's content (markdown, derived from HTML when present) and its attachment (same `mxc_url`, no re-upload) to the chosen room. The forwarded attachment keeps the original attachment type, so its `msgtype` matches the original kind (a sticker is forwarded as `m.image`). Its `filename` is sent only when the original has a non-empty string filename. It then shows `Message forwarded to <room>` and opens that room.

#### Scenario: Forward image
- **WHEN** an image message is forwarded
- **THEN** the new event reuses the original `mxc://` URL

#### Scenario: Forward image without mimetype
- **WHEN** the user forwards an image message, or a sticker, whose event had no `info.mimetype`
- **THEN** the forwarded message has msgtype `m.image`

#### Scenario: Forward attachment without filename
- **WHEN** the user forwards an attachment message whose event had no `filename`
- **THEN** the forwarded content has no `filename` key, and the sent JSON does not contain `"filename":{}`

### Requirement: Forwarding ignores stale attachment info
When a message is forwarded, its saved attachment `mimetype` SHALL be sent only when it is a string, its `size` only when it is a non-negative integer, and its `filename` only when it is a non-empty string; any other saved mimetype or size SHALL be sent as unknown, and any other filename SHALL be left out. When the attachment type gives no msgtype, a mimetype that is not a string SHALL give the msgtype `m.file`. Forwarding SHALL never signal an error because of such values.

#### Scenario: Forwarding a message saved with malformed info
- **WHEN** the user forwards a message whose saved attachment has type `file`, mimetype `3` and size `"5"`, with mxc url `mxc://s/pic`
- **THEN** the forwarded message has msgtype `m.file`, url `mxc://s/pic`, and `info` with `null` mimetype and size, and no error is signaled

#### Scenario: Forwarding a message saved with a malformed filename
- **WHEN** the user forwards a message whose saved attachment has filename `5`
- **THEN** the forwarded content has no `filename` key and no error is signaled
