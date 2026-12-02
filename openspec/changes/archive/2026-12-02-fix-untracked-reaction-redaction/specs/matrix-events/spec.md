## MODIFIED Requirements

### Requirement: Untracked rooms keep no pending events
An untracked room SHALL never add to `pending_events`. An edit, reaction or redaction whose target is neither the kept last message, its applied edit, nor a reaction on it SHALL be dropped, and the room SHALL NOT be marked as changed. Its target cannot arrive until the buffer is opened, and opening the buffer reloads history, which delivers the relation again. Relations that target the kept message SHALL still apply.

#### Scenario: Untracked room drops relations to messages it does not keep
- **WHEN** an untracked room whose kept message is `$last` receives an edit, a reaction and a redaction, each targeting the older message `$old`
- **THEN** `pending_events` stays empty, `$last` is unchanged, and the room is not marked as changed

#### Scenario: Untracked room applies an edit to its kept message
- **WHEN** an untracked room whose kept message is `$last` receives an edit of `$last` from its sender
- **THEN** `$last` shows the edited content and `pending_events` stays empty

#### Scenario: Untracked room redacts its kept message
- **WHEN** an untracked room whose kept message is `$last` receives a redaction of `$last`
- **THEN** `$last` shows `[Redacted]`, has `was_redacted` set, and `pending_events` stays empty

#### Scenario: Opening the room after dropped relations
- **WHEN** an untracked room dropped a reaction to `$old`, and the buffer is then opened and history delivers `$old` and that reaction
- **THEN** `$old` has the reaction exactly once

## ADDED Requirements

### Requirement: Untracked rooms redact reactions on the kept message
An untracked room that receives a redaction of a reaction listed on its kept message SHALL remove that reaction as a tracked room does (see Redactions), deleting its key when the list becomes empty, and SHALL mark the room as changed. A redaction of an id that is not listed SHALL leave the reactions unchanged.

#### Scenario: Untracked room redacts the only reaction on its kept message
- **WHEN** an untracked room whose kept message is `$last` has the only 👍 reaction `$r`, and receives a redaction of `$r`
- **THEN** `$last` has no `👍` key, `pending_events` stays empty, and the room is marked as changed

#### Scenario: Untracked room redacts one of several reactions on its kept message
- **WHEN** an untracked room whose kept message is `$last` has the 👍 reactions `$r1` and `$r2`, and receives a redaction of `$r1`
- **THEN** `reactions["👍"]` of `$last` lists only `$r2`

#### Scenario: Untracked room drops a redaction of an unknown reaction
- **WHEN** an untracked room whose kept message is `$last` has the 👍 reaction `$r`, and receives a redaction of `$other`, an id that is not a reaction on `$last`
- **THEN** `$last` still lists `$r`, `pending_events` stays empty, and the room is not marked as changed

#### Scenario: Saved cache drops the redacted reaction
- **WHEN** an untracked room removed the reaction `$r` from its kept message `$last` and the room cache is then saved
- **THEN** the saved `$last` does not list `$r`
