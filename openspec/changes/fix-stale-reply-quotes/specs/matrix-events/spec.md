# Spec Delta

## ADDED Requirements

### Requirement: Reply quotes follow edits and redactions
A reply's quote SHALL show the replied message's current version. When a received edit or redaction changes the replied message, every reply quoting it SHALL show the change, whether or not the replied message is loaded in the room. An edit SHALL change a quote only under the same rules as for a message (Edits, Edit validation): same sender, newer than the applied edit, and never on a redacted quote. A redacted quote SHALL show the redaction text and no attachment.

#### Scenario: Quote follows an edit of a loaded message
- **WHEN** `$orig` from `@bob:s` is loaded, `$reply` quotes it, and `@bob:s` edits `$orig` to `new`
- **THEN** the quote in `$reply` shows `new` and keeps the id `$orig`

#### Scenario: Quote follows a redaction of a loaded message
- **WHEN** `$orig` from `@bob:s` is loaded, `$reply` quotes it, and `@alice:s` redacts `$orig` with reason `spam`
- **THEN** the quote in `$reply` shows `[Redacted by @alice:s: spam]`, is marked `was_redacted`, and has no attachment

#### Scenario: Quote of an unloaded message follows an edit and a redaction
- **WHEN** `$orig` is known only through the fetched quote, `@bob:s` edits it to `new`, and `@alice:s` then redacts it
- **THEN** the quote first shows `new`, then shows `[Redacted by @alice:s]`, and a later edit does not change it

#### Scenario: Redacting the edit shown by a quote of an unloaded message
- **WHEN** `$orig` with content `question` is known only through the fetched quote, `@bob:s` edits it to `new` with `$e`, and a redaction of `$e` arrives, in a tracked or an untracked room
- **THEN** the quote shows `question` again and keeps the id `$orig`, and the room is marked as changed

#### Scenario: Redacting another edit does not change the quote
- **WHEN** the quote of an unloaded `$orig` shows the edit `$e` and a redaction of another edit of `$orig` arrives
- **THEN** the quote still shows the content of `$e`

#### Scenario: Quote filled from the room follows its edit after the room drops it
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing the edit `$e2`, the room is untracked and no longer keeps `$orig`, and a redaction of `$e2` arrives
- **THEN** the quote shows the original content of `$orig`

#### Scenario: Invalid edit does not change the quote
- **WHEN** `$reply` quotes `$orig` from `@bob:s` and `@mallory:s` sends an edit of `$orig`
- **THEN** the quote still shows the original content

### Requirement: Reply quotes follow the room's message
When the replied message is added to the room after a reply quoted it, including from paginated history or after the room's buffer is opened again, every reply quoting it SHALL show that message's content, formatted content, attachment and redaction state. A message that arrives already redacted or with a bundled edit SHALL update the quote the same way.

#### Scenario: Reopened room delivers the replied message already redacted
- **WHEN** `$reply` quotes `$orig` with content `question`, the buffer is closed and opened again, and history delivers `$orig` with empty content and `unsigned.redacted_because`
- **THEN** the quote shows the redaction text of `$orig` and is marked `was_redacted`

#### Scenario: History delivers the replied message with a bundled edit
- **WHEN** `$reply` quotes `$orig` with content `question`, the buffer is closed and opened again, and history then delivers `$orig` from `@bob:s` with a bundled `m.replace` `$e` from `@bob:s` whose new body is `new`
- **THEN** the quote shows `new`, and after the buffer is closed again, a redaction of `$e` makes it show `question`

### Requirement: A loaded message fills a pending quote
A quote still waiting for its fetch, or whose fetch failed, SHALL be filled from the replied message when the room stores it, and SHALL no longer be marked as failed. A fetch answered after that SHALL NOT change the quote.

#### Scenario: A quote whose fetch failed is filled when the message loads
- **WHEN** the fetch of `$orig` for the quote in `$reply` failed transiently, and `$orig` from `@bob:s` with content `question` is then added to the room
- **THEN** the quote shows `question` from `@bob:s`, is no longer a placeholder, and is no longer marked as failed

#### Scenario: A late fetch does not override the loaded message
- **WHEN** the fetch of `$orig` is still in flight, `$orig` is loaded with the applied edit `new`, and the fetch then answers with content `question`
- **THEN** the quote still shows `new`

### Requirement: Untracked rooms still update reply quotes
In an untracked room, an edit or redaction that is dropped because its target is not kept SHALL still update every reply quote of that target (see Reply quotes follow edits and redactions). Nothing SHALL be added to `pending_events`. The room SHALL be marked as changed only when a quote changed. This refines Untracked rooms keep no pending events.

#### Scenario: Untracked room redacts a quoted message
- **WHEN** `$reply` quotes `$old`, the buffer is closed, and a redaction of `$old` arrives
- **THEN** the quote shows the redaction text and is marked `was_redacted`, `pending_events` stays empty, and the room is marked as changed

#### Scenario: Untracked room redacts the applied edit of a quoted message
- **WHEN** the buffer is closed, the room keeps `$old` from `@bob:s` as its last message with the applied edit `$edit` (body `new`), `$reply` quotes `$old` and shows `new`, and a redaction of `$edit` arrives
- **THEN** `$old` shows its original content, the quote of `$old` in `$reply` shows that original content too, `pending_events` stays empty, and the room is marked as changed

#### Scenario: Untracked room edits a quoted message
- **WHEN** `$reply` quotes `$old` from `@bob:s`, the buffer is closed, and `@bob:s` edits `$old` to `new`
- **THEN** the quote shows `new` and `pending_events` stays empty
