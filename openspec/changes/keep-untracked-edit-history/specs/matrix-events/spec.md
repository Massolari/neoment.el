# Spec Delta

## ADDED Requirements

### Requirement: Untracked rooms revert to the newest remaining edit
In an untracked room, redacting the applied edit of the kept message SHALL revert it to the newest valid edit the room received for it that is not redacted, as a tracked room does. Only when no such edit is known SHALL it show its original version. Reply quotes of the kept message SHALL show the same version.

#### Scenario: Redact the newest of two edits in an untracked room
- **WHEN** an untracked room keeps `$h` with content `hello`, `$h` is edited by `$e1` (ts 10, `v1`) and then `$e2` (ts 20, `v2`), and then `$e2` is redacted
- **THEN** `$h` shows `v1`, its `edit_data` has the id `$h` and the timestamp 10, and the room is marked as changed

#### Scenario: Redact both edits in an untracked room
- **WHEN** an untracked room keeps `$h` with content `hello`, `$h` is edited by `$e1` and `$e2`, and then `$e2` and `$e1` are redacted in that order
- **THEN** `$h` shows `hello`, has no `edit_data`, and its id is `$h`

#### Scenario: An older edit arriving late is remembered
- **WHEN** an untracked room keeps `$h`, its edit `$e2` (ts 20, `v2`) arrives, then its edit `$e1` (ts 10, `v1`) arrives, and then `$e2` is redacted
- **THEN** `$h` shows `v1`

#### Scenario: Edits seen while tracked are remembered after closing
- **WHEN** tracked room message `$h` is edited by `$e1` (`v1`) and `$e2` (`v2`), the buffer is closed so the room keeps `$h`, and then `$e2` is redacted
- **THEN** `$h` shows `v1`

#### Scenario: Quote of the kept message follows the revert
- **WHEN** an untracked room keeps `$h`, which was edited by `$e1` (`v1`) and `$e2` (`v2`), a cached reply quote of `$h` shows `v2`, and `$e2` is redacted
- **THEN** the quote shows `v1` and keeps the id `$h`

#### Scenario: Invalid edits are not remembered
- **WHEN** an untracked room keeps `$h` from `@alice:s`, `@mallory:s` sends edit `$m` of `$h`, `@alice:s` sends edit `$e` (`v1`), and then `$e` is redacted
- **THEN** `$h` shows its original content

### Requirement: Redacted edits are never shown again
Redacting a valid edit that is not the one shown SHALL change nothing shown, and that edit SHALL NOT be shown by any later revert of the message or of its reply quotes, in a tracked or an untracked room.

#### Scenario: Redact an older edit, then the newest, in an untracked room
- **WHEN** an untracked room keeps `$h` with content `hello`, edited by `$e1` (`v1`) and `$e2` (`v2`), and `$e1` is redacted and then `$e2` is redacted
- **THEN** `$h` shows `v2` after the first redaction and `hello` after the second

#### Scenario: Redact an older edit while tracked, then the newest after closing
- **WHEN** tracked room message `$h` with content `hello` is edited by `$e1` and `$e2`, `$e1` is redacted, the buffer is closed so the room keeps `$h`, and then `$e2` is redacted
- **THEN** `$h` shows `hello`

#### Scenario: Redact an older edit of a quoted unloaded message
- **WHEN** the quote of an unloaded `$orig` with content `question` received the edits `$e1` (`v1`) and `$e2` (`v2`), and `$e1` is redacted and then `$e2` is redacted
- **THEN** the quote shows `v2` after the first redaction and `question` after the second

### Requirement: Remembered edits are bounded and belong to their message
Each message and each reply quote SHALL remember at most its 8 newest valid edits, by timestamp, and SHALL NOT save them to the cache on disk. Redacting the message SHALL forget its edits. When an untracked room replaces its kept message with a newer message, the newer message SHALL start with no remembered edits. An edit whose `origin_server_ts` is not a number SHALL be remembered with the timestamp 0, so that remembering later edits never fails.

#### Scenario: Only the newest edits are remembered
- **WHEN** an untracked room keeps `$h` with content `hello`, `$h` receives 9 valid edits with timestamps 1 to 9 and bodies `v1` to `v9`, and then the redactions of `$e9` down to `$e2` arrive in that order
- **THEN** `$h` shows `v8`, `v7`, ..., `v2` after each redaction in turn, and after the last one it shows `hello`, as `$e1` was no longer remembered

#### Scenario: A new kept message does not inherit edits
- **WHEN** an untracked room keeps `$h` edited by `$e1` (`v1`), newer message `$n` arrives and becomes the kept message, and then a redaction of `$e1` arrives
- **THEN** the room keeps only `$n`, `$n` is unchanged, and its content is the content it arrived with

#### Scenario: Redaction forgets edits
- **WHEN** an untracked room keeps `$h` edited by `$e1` and `$e2`, `$h` is redacted, and then `$e2` is redacted
- **THEN** `$h` still shows its redaction text and has no `edit_data`

### Requirement: Reply quotes revert to their newest remaining edit
Redacting the edit a reply quote shows, when the room does not store the quoted message, SHALL revert the quote to the newest remaining valid edit the quote received or copied from the room's message, otherwise to the original version. The quote SHALL keep the quoted message's id.

#### Scenario: Quote reverts to the previous edit
- **WHEN** the quote of an unloaded `$orig` with content `question` shows `$e2` (`v2`) after receiving `$e1` (`v1`), and `$e2` is redacted
- **THEN** the quote shows `v1` and keeps the id `$orig`

## MODIFIED Requirements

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

#### Scenario: Redacting the newest of two edits shown by a quote of an unloaded message
- **WHEN** `$orig` with content `question` is known only through the fetched quote, `@bob:s` edits it with `$e1` (ts 10, `v1`) and `$e2` (ts 20, `v2`), and a redaction of `$e2` arrives, in a tracked or an untracked room
- **THEN** the quote shows `v1`, keeps the id `$orig`, and the room is marked as changed

#### Scenario: Redacting another edit does not change the quote
- **WHEN** the quote of an unloaded `$orig` shows the edit `$e` and a redaction of another edit of `$orig` arrives
- **THEN** the quote still shows the content of `$e`

#### Scenario: Quote filled from the room follows its edit after the room drops it
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing its only edit `$e2`, the room is untracked and no longer keeps `$orig`, and a redaction of `$e2` arrives
- **THEN** the quote shows the original content of `$orig`

#### Scenario: Quote filled from the room keeps the room's earlier edits
- **WHEN** the room's `$orig` with content `question` was edited by `$e` (`new`) and `$e2` (`newer`), the quote of `$orig` was filled from it showing `newer`, the room is untracked and no longer keeps `$orig`, and a redaction of `$e2` arrives
- **THEN** the quote shows `new`

#### Scenario: Quote of a loaded message remembers a late older edit
- **WHEN** the room's `$orig` with content `question` shows `$e2` (ts 7, `newer`) and its quote was filled from it, `$e1` (ts 6, `new`) arrives late, the room is untracked and no longer keeps `$orig`, and a redaction of `$e2` arrives
- **THEN** the quote shows `newer` after `$e1` arrives, the room is not marked as changed by `$e1`, and the quote shows `new` after the redaction

#### Scenario: Quote of a loaded message forgets a redacted older edit
- **WHEN** the tracked room's `$orig` with content `question` was edited by `$e` (ts 6, `new`) and then `$e2` (ts 7, `newer`) while quoted, `$e` is redacted, the room is untracked and no longer keeps `$orig`, and a redaction of `$e2` arrives
- **THEN** the redaction of `$e` does not mark the room as changed, and the quote shows `question` after the redaction of `$e2`

#### Scenario: Invalid edit does not change the quote
- **WHEN** `$reply` quotes `$orig` from `@bob:s` and `@mallory:s` sends an edit of `$orig`
- **THEN** the quote still shows the original content
