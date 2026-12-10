## MODIFIED Requirements

### Requirement: Initial content
Edit mode SHALL prefill the message's edit text (see "Edit text") as its non-empty lines, with point at the end. When the edit carries an attachment whose filename equals the message's plain `content`, the content is not a caption and the buffer SHALL start empty. Other modes start empty and focused. The buffer SHALL have markdown highlighting.

#### Scenario: Edit prefill
- **WHEN** the user edits a message with content `hello\nworld`
- **THEN** the compose buffer contains those two lines and point is at the end

#### Scenario: Edit of an attachment with a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `nice view`
- **THEN** the compose buffer contains `nice view`

#### Scenario: Edit of an attachment without a caption
- **WHEN** the user edits an attachment message with filename `a.png` and content `a.png`
- **THEN** the compose buffer is empty

## ADDED Requirements

### Requirement: Edit text
A message's edit text SHALL be its plain `content` when it has no formatted content, or when its formatted content equals the HTML a message with that `content` would be sent with to the same room (see "Text message event"). Otherwise it SHALL be the formatted content converted to markdown, as forwarding converts it, with each link to `https://matrix.to/#/<user id>` replaced by that user id.

#### Scenario: Formatting from another client
- **WHEN** the user edits their message with body `see docs` and `formatted_body` `see <strong>docs</strong>`
- **THEN** the compose buffer contains `see **docs**`
- **AND** sending it unchanged sends `formatted_body` `see <strong>docs</strong>` in `m.new_content`

#### Scenario: Formatted caption
- **WHEN** the user edits their image message `a.png` with body `nice view` and `formatted_body` `<em>nice</em> view`
- **THEN** the compose buffer contains `*nice* view`

#### Scenario: Message written in neoment
- **WHEN** the user edits their message with body `my_var here` and the `formatted_body` neoment sent for it
- **THEN** the compose buffer contains `my_var here`

#### Scenario: Plain message
- **WHEN** the user edits their message with body `hello` and no `formatted_body`
- **THEN** the compose buffer contains `hello`

#### Scenario: Mention pill becomes the user id
- **WHEN** the user edits their message with body `hi Alice, see this` and `formatted_body` `hi <a href="https://matrix.to/#/@alice:s">Alice</a>, see <em>this</em>`
- **THEN** the compose buffer contains `hi @alice:s, see *this*`
- **AND** when Alice's display name is known, sending it unchanged lists `@alice:s` in `m.new_content.m.mentions.user_ids`

#### Scenario: Mention with a changed display name
- **WHEN** the user edits their neoment message `hi @alice:s`, sent when Alice was `Alice`, and Alice is now `Ally`
- **THEN** the compose buffer contains `hi @alice:s`

#### Scenario: Other matrix.to links stay links
- **WHEN** the user edits their message whose `formatted_body` is `go <a href="https://matrix.to/#/#room:s">here</a> <b>now</b>`
- **THEN** the compose buffer contains `go [here](https://matrix.to/#/#room:s) **now**`

#### Scenario: Reply fallback is not prefilled
- **WHEN** the user edits their reply written in another client, with body `> <@bob:s> hi\n\nhello` and `formatted_body` `<mx-reply><blockquote>hi</blockquote></mx-reply><b>hello</b>`
- **THEN** the compose buffer contains `**hello**`
