# Spec Delta

## ADDED Requirements

### Requirement: Skipped events apply as history
Events loaded to fill the gap of a limited sync SHALL apply like a history page: they SHALL NOT change the room's current state, SHALL NOT notify, SHALL NOT change the unread notification and highlight counts, and an event already seen SHALL be ignored. A skipped message from another user SHALL still count as unread activity when it is newer than the known one.

#### Scenario: Skipped name change
- **WHEN** a limited sync sets the room name to `New` and the gap holds an older `m.room.name` `Old`
- **THEN** the name is still `New`, and the timeline shows the message for `Old`

#### Scenario: Counts and notifications
- **WHEN** a limited sync brings `notification_count` 3 and one message, and the gap then brings the two others
- **THEN** exactly one desktop notification was sent, and the count is still 3

#### Scenario: Last message
- **WHEN** a gap before `$4` is filled
- **THEN** `$4` is still the room's last message and last activity

#### Scenario: Own message after an unread one
- **WHEN** a limited sync brings only the user's own message, sent from another device, no receipt or marker covers Bob's message before it, and the gap brings Bob's message
- **THEN** the room is unread until its buffer is shown

### Requirement: Relations across a gap
Edits, reactions and redactions among the skipped events, or received by the limited sync, SHALL apply to their targets whatever page or order they arrive in.

#### Scenario: Edit received before its target
- **WHEN** the limited sync brings an edit of the skipped message `$2`, and the gap then brings `$2`
- **THEN** `$2` is shown edited

#### Scenario: Relations to an older message
- **WHEN** the skipped events hold a reaction to and an edit of `$1`, loaded before the gap
- **THEN** `$1` shows both

#### Scenario: Relation and target in different pages
- **WHEN** the first page holds a redaction of a message that is in the second page
- **THEN** the message is shown as redacted once the second page arrives

#### Scenario: Skipped redaction
- **WHEN** the skipped events hold a redaction of the loaded message `$1`
- **THEN** `$1` is shown as redacted

### Requirement: Own messages in a gap
An event of the user's own message loaded for a gap SHALL replace its local echo, as any event does. An own event fetched because a limited sync skipped it SHALL NOT end the loading of the gap it is in.

#### Scenario: Echo event in a gap page
- **WHEN** a gap page holds the event of a local echo before that event is fetched alone
- **THEN** the message is shown exactly once, at its place in the gap, also after the fetch is answered

#### Scenario: Own event fetched inside a gap
- **WHEN** the own message `$3` is fetched alone, and a gap page then holds `$3` and has an `end`
- **THEN** the next page is requested, and `$3` is shown once

### Requirement: Gaps are not kept
The gaps of a room SHALL be forgotten when its last buffer is closed, and SHALL NOT be saved in the cache.

#### Scenario: Close and open a room with a gap
- **WHEN** the user closes the only buffer of a room with a gap and opens it again
- **THEN** the history is loaded from the current sync position and no missing messages line is shown
