## ADDED Requirements

### Requirement: Reply quotes take the room's message edit state
When a quote is filled from the replied message the room holds, it SHALL take that message's edit state: when the message shows an edit, the quote SHALL record that edit and its timestamp exactly as a live edit applied to the quote would; when the message shows no edit, the quote SHALL record none. Later edits SHALL then change the quote only when newer than the recorded one.

#### Scenario: Quote filled from an edited message keeps its edit state
- **WHEN** `$reply` quotes `$orig` from `@bob:s`, and the room's `$orig` shows the edit `$e` with ts 20
- **THEN** the quote shows the content of `$e`, keeps the id `$orig`, and records the edit `$e` with ts 20, as a quote changed by a live edit `$e` with ts 20 would

#### Scenario: Quote filled from an unedited message records no edit
- **WHEN** `$reply` quotes `$orig`, and the room's `$orig` shows no edit
- **THEN** the quote records no edit

#### Scenario: Older edit after the room drops the message does not change the quote
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing the edit `$e` with ts 20, the room no longer holds `$orig`, and an edit of `$orig` from `@bob:s` with ts 15 arrives
- **THEN** the quote still shows the content of `$e`, and a later edit with ts 30 changes it
