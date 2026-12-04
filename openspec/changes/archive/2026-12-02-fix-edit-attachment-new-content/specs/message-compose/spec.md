## ADDED Requirements

### Requirement: Edit with an attachment
An edit that carries an attachment SHALL put the attachment's `msgtype` (from its mimetype, as for an attachment message), `filename`, `url` and `info {mimetype, size}` inside `m.new_content`, with the caption content. The outer content SHALL stay the text fallback of an edit: `msgtype` `m.text`, `body` `"* "`+caption, the top-level `m.mentions` and the `m.replace` relation, without `filename`, `url` or `info`.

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
- **WHEN** a message is edited with an attachment that has no mimetype or size
- **THEN** `m.new_content` has `msgtype` `m.file` and `info` with `mimetype` and `size` null, and the content serializes to JSON
