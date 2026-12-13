## ADDED Requirements

### Requirement: Text message request
A message SHALL be sent as `PUT /rooms/<r>/send/m.room.message/<txn>` with a unique per-client txn prefix. The content SHALL be `{msgtype:"m.text", body:<raw markdown>, format:"org.matrix.custom.html", formatted_body:<html>, "m.mentions":{user_ids}}`.

#### Scenario: Plain text message request
- **WHEN** the user sends `hello` in room `!r:s`
- **THEN** a `PUT /rooms/!r:s/send/m.room.message/<txn>` request is sent whose content has `msgtype` `m.text`, `body` `hello` and `format` `org.matrix.custom.html`

### Requirement: Mention links in sent messages
In the HTML of a sent message, `@user:server` SHALL become a `matrix.to` link with the display name, and be listed in `m.mentions`, only when the display name is known (differs from the id). Which text is a `@user:server` mention is defined in "Mention extent". The display name in the link SHALL be HTML-escaped. The display name is the mentioned user's display name in the room the message is sent to.

#### Scenario: Known mention
- **WHEN** the body is `hi @alice:s` and Alice's display name is known
- **THEN** `formatted_body` links `https://matrix.to/#/@alice:s` with text `Alice`, and `m.mentions.user_ids` contains `@alice:s`

#### Scenario: Unknown mention
- **WHEN** the mentioned user's display name is unknown
- **THEN** the id stays plain text and is not in `m.mentions`

#### Scenario: Mention uses the room's name
- **WHEN** the body is `hi @alice:s`, sent to `!r:s` where `@alice:s` is `Ally`, and `@alice:s` is `Alice` in another room
- **THEN** `formatted_body` links `https://matrix.to/#/@alice:s` with text `Ally`

#### Scenario: Mention name is escaped
- **WHEN** the body is `hi @alice:s` and Alice's display name is `A</a><img src=x>`
- **THEN** the link text in `formatted_body` is `A&lt;/a&gt;&lt;img src=x&gt;`, and no `<img>` element is produced

### Requirement: Reply relation
A reply SHALL add `m.relates_to.m.in_reply_to.event_id = <effective id>`.

#### Scenario: Reply to edited message
- **WHEN** replying to a message that was edited
- **THEN** `in_reply_to.event_id` is the original event id

### Requirement: Thread relation
A thread message SHALL set `m.relates_to = {rel_type:"m.thread", event_id:<root>, is_falling_back:true}`. When it is a reply it SHALL instead set `m.in_reply_to` and omit `is_falling_back`.

#### Scenario: Reply inside a thread
- **WHEN** the user replies `ok` to a message from `@bob:s` inside a thread
- **THEN** `m.relates_to` has `m.in_reply_to` and no `is_falling_back`, and `m.mentions.user_ids` is `["@bob:s"]`

### Requirement: Reply mentions the replied-to sender
A reply SHALL add the replied message's sender to `m.mentions.user_ids` (after any body mentions, without duplicates), unless that sender is the current user.

#### Scenario: Reply mentions the replied-to sender
- **WHEN** the user replies `ok` to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Reply sender merged with body mentions
- **WHEN** the user replies `hi @alice:s` (known display name) to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@alice:s", "@bob:s"]`

#### Scenario: Replied-to sender already mentioned
- **WHEN** the user replies `hi @bob:s` (known display name) to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Reply to own message
- **WHEN** the user replies `ok` to their own message
- **THEN** the content has no `m.mentions`

#### Scenario: Thread message without reply
- **WHEN** the user sends `ok` in a thread without replying to a message
- **THEN** the content has no `m.mentions`

### Requirement: Edit of a reply mentions the replied-to sender
An edit of a reply SHALL keep the replied message's sender in `m.new_content.m.mentions` when the replied message is loaded. It SHALL be in the top-level `m.mentions` only when the edited version did not mention it (see Edit event).

#### Scenario: Edit of a reply
- **WHEN** the user edits their reply, whose mentions are `["@bob:s"]`, to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Edit of a reply that did not mention its sender
- **WHEN** the user edits their reply, whose mentions are empty, to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `["@bob:s"]`

## MODIFIED Requirements

### Requirement: Edit text
A message's edit text SHALL be its plain `content` when it has no formatted content, or when its formatted content equals the HTML a message with that `content` would be sent with to the same room (see "Mention links in sent messages"), comparing user mention links by user id only. Otherwise it SHALL be the formatted content as editable markdown (see "Editable markdown"), each link to `https://matrix.to/#/<user id>` replaced by that user id, even when its text holds brackets.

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

## REMOVED Requirements

### Requirement: Text message event
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Text message request", "Mention links in sent messages", which hold its text and all of its scenarios.

### Requirement: Reply and thread relations
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Reply relation", "Thread relation", "Reply mentions the replied-to sender", "Edit of a reply mentions the replied-to sender", which hold its text and all of its scenarios.
