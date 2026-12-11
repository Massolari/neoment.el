# Spec Delta

## ADDED Requirements

### Requirement: Reply quotes show the loaded replied message
While the room stores the replied message, a reply's quote SHALL show that stored message as it currently is: its sender, content, formatted content, attachment, mentions, redaction state and edit state. This SHALL hold on every path that changes the stored message, without a separate update of the quote. Readers of the quote (the timeline, editing a reply) SHALL see the same message.

#### Scenario: Quote shows an edit of a loaded message
- **WHEN** `$orig` from `@bob:s` is loaded, `$reply` quotes it, and `@bob:s` edits `$orig` to `new`
- **THEN** the rendered quote of `$reply` shows `new`

#### Scenario: Quote shows a pending edit released when the message loads
- **WHEN** `$reply` quotes `$orig`, an edit of `$orig` to `new` from its sender arrives before `$orig`, and `$orig` is then added to the room
- **THEN** the rendered quote of `$reply` shows `new`

#### Scenario: Quote shows the loaded message whatever its stored id
- **WHEN** `$orig` is loaded showing its applied edit `$e`, and `$reply` quotes `$orig`
- **THEN** the rendered quote shows the content of `$e`, and going to the replied message from `$reply` lands on `$orig`

#### Scenario: Editing a reply to a loaded message
- **WHEN** the user edits their reply whose replied message `$orig` from `@bob:s` is loaded
- **THEN** the edit treats `$orig` as loaded and keeps `@bob:s` in `m.new_content.m.mentions`

### Requirement: Replies to loaded messages are not fetched
A reply whose replied message is stored in the room when the reply is processed SHALL NOT send `GET /rooms/<r>/event/<id>` for it and SHALL show the stored message's quote at once, without a placeholder.

#### Scenario: Reply to a loaded message
- **WHEN** `$orig` from `@bob:s` with content `question` is loaded and a reply to `$orig` arrives
- **THEN** no request to `/rooms/<r>/event/$orig` is sent and the reply's quote shows `question` from `@bob:s`

### Requirement: Reply quotes keep the version of a message that leaves the room
When the room stops storing a replied message that a reply quote is kept for (its buffer is closed, its buffer is opened again, or an untracked room replaces its kept message with a newer one), the quote SHALL keep the version the message showed at that moment, with the edits it remembered, so that later edits, redactions and reverts apply to it as for a quote of an unloaded message.

#### Scenario: Closing the buffer keeps the loaded message's version
- **WHEN** the newest message `$reply` quotes the loaded `$orig`, which shows its edit `$e2` (`newer`) after `$e` (`new`), and the buffer is closed
- **THEN** the quote of `$reply` shows `newer`, and a redaction of `$e2` then makes it show `new`

#### Scenario: Untracked room replaces its kept replied message
- **WHEN** a quote is kept for `$h`, the untracked room keeps `$h` and receives an edit of it to `hi`, and a newer message `$n` then replaces `$h` as the kept message
- **THEN** the quote of `$h` shows `hi`

## MODIFIED Requirements

### Requirement: Reply quotes follow the room's message
When the replied message is added to the room after a reply quoted it, including from paginated history or after the room's buffer is opened again, every reply quoting it SHALL show that message's content, formatted content, attachment and redaction state, as long as the room stores it (see Reply quotes show the loaded replied message). A message that arrives already redacted or with a bundled edit SHALL be shown the same way.

#### Scenario: Reopened room delivers the replied message already redacted
- **WHEN** `$reply` quotes `$orig` with content `question`, the buffer is closed and opened again, and history delivers `$orig` with empty content and `unsigned.redacted_because`
- **THEN** the quote shows the redaction text of `$orig` and is marked `was_redacted`

#### Scenario: History delivers the replied message with a bundled edit
- **WHEN** `$reply` quotes `$orig` with content `question`, the buffer is closed and opened again, and history then delivers `$orig` from `@bob:s` with a bundled `m.replace` `$e` from `@bob:s` whose new body is `new`
- **THEN** the quote shows `new`, and after the buffer is closed again, a redaction of `$e` makes it show `question`

### Requirement: A loaded message fills a pending quote
A quote still waiting for its fetch, or whose fetch failed, SHALL show the replied message once the room stores it, and the next reply to that message SHALL NOT fetch it again while the room stores it. A fetch answered after that SHALL NOT change what the quote shows, and a final fetch failure SHALL NOT remove the quote from the replies waiting for it.

#### Scenario: A quote whose fetch failed is filled when the message loads
- **WHEN** the fetch of `$orig` for the quote in `$reply` failed transiently, and `$orig` from `@bob:s` with content `question` is then added to the room
- **THEN** the quote shows `question` from `@bob:s` and is not a placeholder, and a new reply to `$orig` sends no request for it

#### Scenario: A late fetch does not override the loaded message
- **WHEN** the fetch of `$orig` is still in flight, `$orig` is loaded with the applied edit `new`, and the fetch then answers with content `question`
- **THEN** the quote still shows `new`

#### Scenario: A late final failure keeps the quote of a loaded message
- **WHEN** the fetch of `$orig` is still in flight, `$orig` is loaded, and the fetch then fails with HTTP 404
- **THEN** `$reply` still quotes `$orig` and shows it
