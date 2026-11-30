# Spec Delta

## MODIFIED Requirements

### Requirement: Redactions
`m.room.redaction` of an unknown target SHALL be pending. A target that is already redacted is ignored. Redacting an edit event that was applied (the edit's sender matches the message's sender, and the message is neither a state message nor redacted) SHALL keep the message and revert it to its previous version: the newest remaining valid edit that is not redacted, otherwise the original content, formatted content and attachment. Otherwise the message MUST be left unchanged. Redacting a normal message SHALL set content `[Redacted]` (or `[Redacted: <reason>]`) and `was_redacted`, and clear any applied edit (`edit_data` and the edit's id). An `m.sticker` target SHALL be redacted exactly like an `m.room.message` target, and lose its attachment. Redacting a reaction SHALL remove it, and delete the key when its list becomes empty.

#### Scenario: Redact last reaction
- **WHEN** the only 👍 reaction on a message is redacted
- **THEN** the message has no `👍` key

#### Scenario: Redact a foreign edit
- **WHEN** `@mallory:s` sends an `m.replace` of a message from `@alice:s` and then redacts that edit
- **THEN** the message from `@alice:s` is still in the room with its original content

#### Scenario: Redact an edit of a state message
- **WHEN** `@alice:s` sends an `m.replace` of her own membership event and then redacts that edit
- **THEN** the membership event is still in the room with its original content

#### Scenario: Redaction after an edit
- **WHEN** message `$s` is edited by `$e` and then `$s` is redacted
- **THEN** `$s` shows `[Redacted]`, its id is `$s` and it has no `edit_data`

#### Scenario: Redacting an ignored edit
- **WHEN** `$s` is redacted, an edit `$e` of `$s` is ignored, and then `$e` is redacted
- **THEN** `$s` is still in the room with its redaction text

#### Scenario: Redact the only edit
- **WHEN** message `$h` with content `hello` is edited to `hi` by `$he`, and then `$he` is redacted
- **THEN** `$h` is still in the room, shows `hello`, has no `edit_data`, its id is `$h`, and the room is marked as changed

#### Scenario: Redact the newest of two edits
- **WHEN** message `$h` is edited by `$e1` (ts 10, `one`) and `$e2` (ts 20, `two`), and then `$e2` is redacted
- **THEN** `$h` shows `one`, and its `edit_data` has the id `$h` and the timestamp 10

#### Scenario: Redact an older edit
- **WHEN** message `$h` is edited by `$e1` (ts 10, `one`) and `$e2` (ts 20, `two`), and then `$e1` is redacted
- **THEN** `$h` still shows `two` and still has `edit_data` with the timestamp 20

#### Scenario: Redact both edits
- **WHEN** message `$h` with content `hello` is edited by `$e1` and `$e2`, and then `$e2` and `$e1` are redacted in that order
- **THEN** `$h` shows `hello` and has no `edit_data`

#### Scenario: Redact an edit that changed an attachment
- **WHEN** image message `$i` with url `mxc://a` is edited to url `mxc://b` by `$ie`, and then `$ie` is redacted
- **THEN** `$i` has the attachment with url `mxc://a`

#### Scenario: Redact an edit in a room that is not open
- **WHEN** an untracked room's last message `$h` was edited by `$he`, and then `$he` is redacted
- **THEN** `$h` is still stored, shows its original content, and has no `edit_data`

#### Scenario: Redact a sticker
- **WHEN** a tracked room has sticker `$st` with an image `url`, and a redaction of `$st` with reason `oops` arrives
- **THEN** the room is marked as changed, `$st` shows `[Redacted: oops]`, has `was_redacted` set and has no attachment

#### Scenario: Pending redaction of a sticker
- **WHEN** a redaction of unknown `$st` arrives, and then sticker `$st` arrives
- **THEN** `$st` shows `[Redacted]`, has `was_redacted` set and has no attachment
