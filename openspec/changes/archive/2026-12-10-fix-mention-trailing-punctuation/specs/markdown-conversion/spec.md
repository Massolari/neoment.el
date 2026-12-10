## ADDED Requirements

### Requirement: Mention extent when sending
When sending, a `@local:server` mention SHALL end at the end of its server name (with an optional `:port`), and punctuation right after it SHALL be formatted as ordinary text. A user id inside a markdown link's text or URL SHALL NOT be set aside as a mention, so the link is converted.

#### Scenario: Punctuation after a mention
- **WHEN** the input is `hi @foo_bar:s, *there*`
- **THEN** the output is `hi @foo_bar:s, <em>there</em>`

#### Scenario: User id inside a link URL
- **WHEN** the input is `[x](https://matrix.to/#/@bob:s)`
- **THEN** the output is `<a href="https://matrix.to/#/@bob:s">x</a>`
