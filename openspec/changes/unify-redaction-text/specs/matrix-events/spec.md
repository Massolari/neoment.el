## ADDED Requirements

### Requirement: Redaction text
The text shown for a redacted message SHALL follow one rule, whether the redaction arrived live as an `m.room.redaction` event or with the message as `unsigned.redacted_because`. The text SHALL be `[Redacted]`. When the redactor is known and is not the message's author, ` by <name>` SHALL be added, where `<name>` is the redactor's display name. When the redaction's `content.reason` is a non-empty string, `: <reason>` SHALL be added after that. A redaction without a known redactor SHALL be treated as made by the author.

#### Scenario: Author redacts without reason
- **WHEN** an author redacts their own message, live or already redacted on the server, with no reason
- **THEN** the text is `[Redacted]`

#### Scenario: Author redacts with reason
- **WHEN** an author redacts their own message with reason `oops`
- **THEN** the text is `[Redacted: oops]`

#### Scenario: Moderator redacts with reason
- **WHEN** a moderator named Mod redacts another user's message with reason `spam`
- **THEN** the text is `[Redacted by Mod: spam]`, live or already redacted on the server

#### Scenario: Moderator redacts live without reason
- **WHEN** a moderator named Mod redacts another user's message live, with no reason
- **THEN** the text is `[Redacted by Mod]`

#### Scenario: Empty reason ignored
- **WHEN** a redaction has reason `""`
- **THEN** the text has no `:` suffix

## MODIFIED Requirements

### Requirement: Message content
`m.room.message` and `m.sticker` events without `content.body` SHALL be ignored, unless they carry `unsigned.redacted_because` (see Server-redacted messages). The message content is `body`. `formatted_content` is `formatted_body` when the format is `org.matrix.custom.html` and it is not `"* "`. `m.new_content` overrides both. Mentions come from `m.mentions.user_ids`. A redacted event (`unsigned.redacted_because`) shows the redaction text (see Redaction text).

#### Scenario: Redacted by moderator
- **WHEN** a message's `redacted_because.sender` differs from the author
- **THEN** its content is `[Redacted by <moderator name>]`

### Requirement: Server-redacted messages
A message event that arrives already redacted (`unsigned.redacted_because`, typically with empty `content`) through sync, history or a single-event fetch SHALL become a message, with the redacted content described in Message content. It SHALL be marked `was_redacted` and carry no attachment, exactly like a message redacted live. When `redacted_because` has no sender, the redaction is treated as made by the author (see Redaction text).

#### Scenario: Already redacted on the server
- **WHEN** an `m.room.message` arrives through sync or history with empty `content` and `unsigned.redacted_because.sender` = `@mod:s`, sent by `@a:s`
- **THEN** a message is added with content `[Redacted by <@mod:s display name>]` and `was_redacted` set

#### Scenario: Redacted by its author on the server
- **WHEN** an `m.room.message` from `@a:s` arrives with empty `content` and `unsigned.redacted_because.sender` = `@a:s`
- **THEN** a message is added with content `[Redacted]` and `was_redacted` set

#### Scenario: Unknown redactor with reason
- **WHEN** an `m.room.message` arrives with empty `content` and `unsigned.redacted_because` has no sender and reason `spam`
- **THEN** a message is added with content `[Redacted: spam]` and `was_redacted` set

#### Scenario: Empty content without redaction
- **WHEN** an `m.room.message` arrives with no `content.body` and no `unsigned.redacted_because`
- **THEN** no message is added

### Requirement: Redactions
In a tracked room, `m.room.redaction` of an unknown target SHALL be pending. In an untracked room, it SHALL never be pending (see Untracked rooms keep no pending events). A target that is already redacted is ignored. Redacting an edit event SHALL remove the edited message entry only when that edit was applied: the edit's sender matches the message's sender, and the message is neither a state message nor redacted. Otherwise the message MUST be left unchanged. Redacting a normal message SHALL set its content to the redaction text (see Redaction text) and `was_redacted`, and clear any applied edit (`edit_data` and the edit's id). An `m.sticker` target SHALL be redacted exactly like an `m.room.message` target, and lose its attachment. Redacting a reaction SHALL remove it, and delete the key when its list becomes empty.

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
- **WHEN** message `$s` is edited by `$e` and then `$s` is redacted by its author
- **THEN** `$s` shows `[Redacted]`, its id is `$s` and it has no `edit_data`

#### Scenario: Redacting an ignored edit
- **WHEN** `$s` is redacted, an edit `$e` of `$s` is ignored, and then `$e` is redacted
- **THEN** `$s` is still in the room with its redaction text

#### Scenario: Redact a sticker
- **WHEN** a tracked room has sticker `$st` with an image `url`, and its author redacts `$st` with reason `oops`
- **THEN** the room is marked as changed, `$st` shows `[Redacted: oops]`, has `was_redacted` set and has no attachment

#### Scenario: Pending redaction of a sticker
- **WHEN** a redaction of unknown `$st` arrives, and then sticker `$st` arrives
- **THEN** `$st` shows the redaction text, has `was_redacted` set and has no attachment
