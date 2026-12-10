## MODIFIED Requirements

### Requirement: Text message event
A message SHALL be sent as `PUT /rooms/<r>/send/m.room.message/<txn>` with a unique per-client txn prefix. The content is `{msgtype:"m.text", body:<raw markdown>, format:"org.matrix.custom.html", formatted_body:<html>, "m.mentions":{user_ids}}`. In the HTML, `@user:server` SHALL become a `matrix.to` link with the display name, and be listed in `m.mentions`, only when the display name is known (differs from the id). Which text is a `@user:server` mention is defined in "Mention extent". The display name in the link SHALL be HTML-escaped. The display name is the mentioned user's display name in the room the message is sent to.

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

## ADDED Requirements

### Requirement: Mention extent
A mention in the body SHALL be `@`, a localpart of `a-z`, `A-Z`, `0-9`, `.`, `_`, `=`, `-`, `/` and `+`, `:`, and a server name: dot-separated labels of `[a-zA-Z0-9-]` or a bracketed IPv6 literal, with an optional `:` and digits port. It SHALL end where that grammar ends, so punctuation after it is not part of the user id. A user id inside inline code, a fenced code block, or a markdown link's text or URL SHALL NOT be a mention.

#### Scenario: Mention followed by punctuation
- **WHEN** the body is `hi @bob:s, there` and Bob's display name is known
- **THEN** `formatted_body` is `hi <a href="https://matrix.to/#/@bob:s">Bob</a>, there` and `m.mentions.user_ids` is `["@bob:s"]`
- **AND** the same holds when the `,` is `.`, `!`, `?`, `)`, `:` or `;`

#### Scenario: Server name with dots and a port
- **WHEN** the body is `ask @bob:matrix.org. or @carol:host:8448!` and both display names are known
- **THEN** `m.mentions.user_ids` is `["@bob:matrix.org", "@carol:host:8448"]`, and the `.` and `!` stay plain text after the links

#### Scenario: Localpart with dots
- **WHEN** the body is `hi @first.last:s, there` and the display name of `@first.last:s` is `First`
- **THEN** `formatted_body` is `hi <a href="https://matrix.to/#/@first.last:s">First</a>, there` and `m.mentions.user_ids` is `["@first.last:s"]`

#### Scenario: Mention at the end of a line
- **WHEN** the body is `hi @bob:s\nthere` and Bob's display name is known
- **THEN** `formatted_body` is `hi <a href="https://matrix.to/#/@bob:s">Bob</a><br />there`

#### Scenario: Mention inside code
- **WHEN** the body is `` run `@bob:s` `` and Bob's display name is known
- **THEN** `formatted_body` is `run <code>@bob:s</code>` and the content has no `m.mentions`

#### Scenario: User id inside a markdown link
- **WHEN** the body is `[profile](https://matrix.to/#/@bob:s)` and Bob's display name is known
- **THEN** `formatted_body` is `<a href="https://matrix.to/#/@bob:s">profile</a>` and the content has no `m.mentions`
