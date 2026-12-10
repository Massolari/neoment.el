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
A message's edit text SHALL be its plain `content` when it has no formatted content, or when its formatted content equals the HTML a message with that `content` would be sent with to the same room (see "Text message event"), comparing user mention links by user id only. Otherwise it SHALL be the formatted content as editable markdown (see "Editable markdown"), each link to `https://matrix.to/#/<user id>` replaced by that user id, even when its text holds brackets.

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
- **WHEN** the user edits their neoment message `> quoted\nhi @alice:s`, sent when Alice was `Alice`, and Alice is now `Alicia`
- **THEN** the compose buffer contains `> quoted\nhi @alice:s`, the plain body unchanged

#### Scenario: Pill with brackets in the display name
- **WHEN** the user edits their message with `formatted_body` `<b>hi</b> <a href="https://matrix.to/#/@carol:s">[Discord] Carol</a>`
- **THEN** the compose buffer contains `**hi** @carol:s`

#### Scenario: Other matrix.to links stay links
- **WHEN** the user edits their message whose `formatted_body` is `go <a href="https://matrix.to/#/#room:s">here</a> <b>now</b>`
- **THEN** the compose buffer contains `go [here](https://matrix.to/#/#room:s) **now**`

#### Scenario: Reply fallback is not prefilled
- **WHEN** the user edits their reply written in another client, with body `> <@bob:s> hi\n\nhello` and `formatted_body` `<mx-reply><blockquote>hi</blockquote></mx-reply><b>hello</b>`
- **THEN** the compose buffer contains `**hello**`

### Requirement: Editable markdown
The edit text's markdown SHALL be the conversion forwarding uses, except that blockquotes SHALL become `> ` lines, spoilers `>!text<!` and custom emoticons their title or alt text, so that sending the edit text unchanged keeps quotes and spoilers. What forwarding and the timeline show SHALL be unchanged.

#### Scenario: Blockquote
- **WHEN** the user edits their message with body `> quoted\n\nanswer` and `formatted_body` `<blockquote>quoted</blockquote><b>answer</b>`
- **THEN** the compose buffer contains `> quoted\n**answer**`, which sends a `<blockquote>`

#### Scenario: Spoiler
- **WHEN** the user edits their message with `formatted_body` `see <span data-mx-spoiler="plot">secret</span>`
- **THEN** the compose buffer contains `see >!secret<!`, which sends `see <span data-mx-spoiler>secret</span>`

#### Scenario: Custom emoticon
- **WHEN** the user edits their message with `formatted_body` `<img data-mx-emoticon src="mxc://s/p" alt=":party:" title=":party:"> <b>done</b>`
- **THEN** the compose buffer contains `:party: **done**`

### Requirement: Kept mentions of an edit
When an edit keeps the stored mentions that its text does not name (an edit of a reply whose replied-to message is not loaded), the named users SHALL be those of the message's edit text.

#### Scenario: Pill named in the edit text
- **WHEN** the user edits their reply to an unloaded message, with body `hi Bob`, `formatted_body` `hi <a href="https://matrix.to/#/@bob:s">Bob</a>` and stored mentions `@bob:s`
- **THEN** `@bob:s` is named by the edit text and is not kept as an unnamed mention
