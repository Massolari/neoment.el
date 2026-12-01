# Spec Delta

## MODIFIED Requirements

### Requirement: Mention completion
After `@`, `completion-at-point` SHALL offer the room's members except the user, matched case-insensitively against user id or display name. It inserts the user id, annotated with the display name. The display name SHALL be the member's display name in the compose buffer's room.

#### Scenario: Complete by display name
- **WHEN** the user types `@ali` and Alice is `@alice:s`
- **THEN** `@alice:s` is offered with annotation `Alice`

#### Scenario: Complete by the room's name
- **WHEN** `@alice:s` is `Ally` in the compose buffer's room and `Alice` in another room with a newer member event, and the user types `@all`
- **THEN** `@alice:s` is offered with annotation `Ally`

### Requirement: Text message event
A message SHALL be sent as `PUT /rooms/<r>/send/m.room.message/<txn>` with a unique per-client txn prefix. The content is `{msgtype:"m.text", body:<raw markdown>, format:"org.matrix.custom.html", formatted_body:<html>, "m.mentions":{user_ids}}`. In the HTML, `@user:server` (regex `@[a-zA-Z0-9_-]+:[^\s]+`) SHALL become a `matrix.to` link with the display name, and be listed in `m.mentions`, only when the display name is known (differs from the id). The display name in the link SHALL be HTML-escaped. The display name is the mentioned user's display name in the room the message is sent to.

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
