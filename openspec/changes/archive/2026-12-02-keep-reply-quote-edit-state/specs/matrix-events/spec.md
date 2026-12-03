## MODIFIED Requirements

### Requirement: Reply quotes follow edits and redactions
A reply's quote SHALL show the replied message's current version, and SHALL record the edit it shows the same way on every path that fills it. Every reply quoting a message SHALL show a received edit or redaction of it, whether or not it is loaded in the room. An edit SHALL change a quote only under the rules for a message (Edits, Edit validation): same sender, newer than the applied edit, never on a redacted quote. A redacted quote SHALL show the redaction text and no attachment.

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

#### Scenario: Quote filled from an edited room message keeps its edit state
- **WHEN** `$reply` quotes `$orig` from `@bob:s`, and the room's `$orig` shows the edit `$e` with ts 20
- **THEN** the quote shows the content of `$e`, keeps the id `$orig`, and records the edit `$e` with ts 20 for `$orig`, as a live edit `$e` with ts 20 applied to the quote would

#### Scenario: Quote filled from a room message whose edit is redacted records no edit
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing its only edit `$e`, and a redaction of `$e` arrives while the room holds `$orig`
- **THEN** the quote shows the original content of `$orig` and records no edit

#### Scenario: Older edit after the room drops the message does not change the quote
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing the edit `$e` with ts 20, the room no longer holds `$orig`, and an edit of `$orig` from `@bob:s` with ts 15 arrives
- **THEN** the quote still shows the content of `$e`, and a later edit with ts 30 changes it

#### Scenario: Fetched event with a bundled edit records that edit
- **WHEN** `$orig` from `@bob:s` with ts 5 and content `question` is known only through the fetched quote, and the fetched event bundles the valid edit `$e` from `@bob:s` with ts 20 and content `new`
- **THEN** the quote shows `new`, keeps the id `$orig` and the timestamp 5, and records the edit `$e` with ts 20 for `$orig`; a later edit of `$orig` with ts 15 does not change it, one with ts 30 does, and a redaction of `$e` (before any later edit) makes it show `question` again
