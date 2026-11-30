## MODIFIED Requirements

### Requirement: Message content
`m.room.message` and `m.sticker` events without `content.body` SHALL be ignored, unless they carry `unsigned.redacted_because` (see Server-redacted messages). The message content is `body`. `formatted_content` is `formatted_body` when the format is `org.matrix.custom.html` and it is not `"* "`. When `m.new_content` is present with a string `body`, it replaces both: the content is its `body`, and `formatted_content` is its own `formatted_body` only when its own `format` is `org.matrix.custom.html`. The outer `body`, `format` and `formatted_body`, which hold the edit's `"* "` fallback, MUST NOT be used. An edit whose `m.new_content` has no string `body` is ignored. This applies whether the edit was received live or came as the replacement of a fetched event. Mentions come from `m.mentions.user_ids`. A redacted event (`unsigned.redacted_because`) shows `[Redacted]`, or `[Redacted by <name>]` when the redactor is not the author.

#### Scenario: Redacted by moderator
- **WHEN** a message's `redacted_because.sender` differs from the author
- **THEN** its content is `[Redacted by <moderator name>]`

#### Scenario: Plain-text edit of a formatted message
- **WHEN** a fetched event is replaced by an edit whose outer content has `formatted_body` `* <b>old</b>` and whose `m.new_content` has only a `body`
- **THEN** the message has no formatted content, and its content is the `m.new_content` body

#### Scenario: Formatted edit
- **WHEN** an edit's `m.new_content` has `format` `org.matrix.custom.html` and a `formatted_body`
- **THEN** the formatted content is that `formatted_body`

#### Scenario: Edit format taken from m.new_content
- **WHEN** an edit's outer content has `format` `org.matrix.custom.html` but its `m.new_content` has a `formatted_body` and no `format`
- **THEN** the message has no formatted content

#### Scenario: Edit without a body
- **WHEN** an edit's `m.new_content` has no `body`
- **THEN** the edit is ignored and the message keeps its content and formatted content
