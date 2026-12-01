# Spec Delta

## MODIFIED Requirements

### Requirement: Message content
`m.room.message` and `m.sticker` events without `content.body` SHALL be ignored, unless they carry `unsigned.redacted_because` (see Server-redacted messages). The message content is `body`. `formatted_content` is `formatted_body` when the format is `org.matrix.custom.html` and it is not `"* "`. When the event is an edit (`m.relates_to.rel_type` is `m.replace`) and `m.new_content` is present with a string `body`, it replaces both: the content is its `body`, and `formatted_content` is its own `formatted_body` only when its own `format` is `org.matrix.custom.html`. The outer `body`, `format` and `formatted_body`, which hold the edit's `"* "` fallback, MUST NOT be used. An edit whose `m.new_content` has no string `body` is ignored. This applies whether the edit was received live or came as the replacement of a fetched event; a bundled replacement without an `m.replace` relation is ignored and the fetched event is shown as is. An `m.new_content` on an event that is not an `m.replace` MUST be ignored. Mentions come from `m.mentions.user_ids`, only when it is a list, keeping only its string elements (no mentions otherwise); when `m.new_content` replaces the content, mentions come from `m.new_content.m.mentions.user_ids` instead (empty when absent), and the attachment comes from `m.new_content`, with its own `msgtype`, when that gives a usable one, otherwise from the outer content. A redacted event (`unsigned.redacted_because`) shows `[Redacted]`, or `[Redacted by <name>]` when the redactor is not the author.

#### Scenario: Redacted by moderator
- **WHEN** a message's `redacted_because.sender` differs from the author
- **THEN** its content is `[Redacted by <moderator name>]`

#### Scenario: Plain-text edit of a formatted message
- **WHEN** a fetched event is replaced by an edit whose outer content has `formatted_body` `* <b>old</b>` and whose `m.new_content` has only a `body`
- **THEN** the message has no formatted content, and its content is the `m.new_content` body

#### Scenario: Formatted edit
- **WHEN** an edit's `m.new_content` has `format` `org.matrix.custom.html` and a `formatted_body`
- **THEN** the formatted content is that `formatted_body`

#### Scenario: Edit format taken from m.new_content
- **WHEN** an edit's outer content has `format` `org.matrix.custom.html` but its `m.new_content` has a `formatted_body` and no `format`
- **THEN** the message has no formatted content

#### Scenario: Edit without a body
- **WHEN** an edit's `m.new_content` has no `body`
- **THEN** the edit is ignored and the message keeps its content and formatted content

#### Scenario: Fetched replacement with new mentions and attachment
- **WHEN** a reply answers an unloaded image message from `@bob:s` with `m.mentions.user_ids` `["@carol:s"]`, and the fetched event's bundled replacement from `@bob:s` has top-level `m.mentions.user_ids` `["@dan:s"]` and an `m.new_content` of msgtype `m.image` with url `mxc://s/new` and `m.mentions.user_ids` `["@carol:s", "@dan:s"]`
- **THEN** the reply quote's mentions are `["@carol:s", "@dan:s"]` and its attachment's `mxc_url` is `mxc://s/new`

#### Scenario: Malformed mentions
- **WHEN** a message, a live edit's `m.new_content` or a fetched replacement's `m.new_content` has `m.mentions.user_ids` `5`, `true`, `false`, `"@me:s"` or `["@me:s", 5, null, "@bob:s"]`
- **THEN** the event is handled without error, and the mentions are empty, or `["@me:s", "@bob:s"]` for the list

#### Scenario: Stray m.new_content ignored
- **WHEN** an image message with body `pic`, url `mxc://s/img` and mentions `["@bob:s"]` has no `m.replace` relation but an `m.new_content` with body `other`, url `mxc://s/other` and mentions `["@carol:s"]`
- **THEN** the message's content is `pic`, its mentions are `["@bob:s"]` and its attachment's `mxc_url` is `mxc://s/img`

#### Scenario: Bundled replacement without an m.replace relation
- **WHEN** a fetched replied event with body `question` has a bundled replacement whose content has an `m.new_content` but no `m.relates_to`
- **THEN** the reply quote shows `question` with the event's own mentions

#### Scenario: Fetched replacement without a usable attachment
- **WHEN** a fetched replied event's valid bundled replacement has a top-level image url `mxc://s/img` and an `m.new_content` of msgtype `m.image` with no usable url
- **THEN** the reply quote keeps the attachment with `mxc_url` `mxc://s/img`

### Requirement: Edits
An `m.replace` relation SHALL change the target's content to `m.new_content`, set its mentions to `m.new_content.m.mentions.user_ids` (empty when absent; the edit's top-level `m.mentions` is never used), set `edit_data = {id: target, timestamp}` and change the message's id to the edit event id, keeping the original key. This happens only if the edit is newer than the last one applied. In a tracked room, edits to unknown targets SHALL be pending. In an untracked room, they SHALL be dropped (see Untracked rooms keep no pending events). Edits embedded in `unsigned["m.relations"]["m.replace"]` SHALL be processed too. A room SHALL always store a message under its effective id (the original event id), never under the id of an edit. An edit whose target has `was_redacted` set MUST be ignored, whatever order the events arrive in.

#### Scenario: Older edit ignored
- **WHEN** an edit with ts 100 arrives after an edit with ts 200 was applied
- **THEN** the content stays at the ts-200 version

#### Scenario: Edited message found by its original id
- **WHEN** message `$o` is edited by `$oe`
- **THEN** the message is stored under the key `$o`, not `$oe`, and a reaction to `$o` is applied to it

#### Scenario: Edit after redaction ignored
- **WHEN** message `$s` is redacted and then an edit of `$s` with a later timestamp arrives
- **THEN** the content of `$s` stays `[Redacted]`, `was_redacted` stays set, its id stays `$s`, and the room is not marked as changed

#### Scenario: Pending redaction then history with an edit
- **WHEN** a redaction of unknown `$s` is pending, and a history page then delivers `$s` and a later edit of `$s`
- **THEN** after the page is handled the content of `$s` is `[Redacted]` and `was_redacted` is set

#### Scenario: Edit of an event redacted on arrival
- **WHEN** event `$s` arrives with `unsigned.redacted_because` and then an edit of `$s` arrives
- **THEN** `$s` has `was_redacted` set, it keeps its redaction text and its id stays `$s`

#### Scenario: Edit adds a mention
- **WHEN** `@alice:s` sent a message with no `m.mentions`, and then edits it with an `m.new_content` whose `m.mentions.user_ids` is `["@me:s"]`
- **THEN** the message's mentions are `["@me:s"]`

#### Scenario: Edit removes mentions
- **WHEN** a message with `m.mentions.user_ids` `["@me:s"]` is edited by its sender with an `m.new_content` that has no `m.mentions`
- **THEN** the message's mentions are empty

#### Scenario: Edit mentions come from the new content
- **WHEN** a message with `m.mentions.user_ids` `["@bob:s"]` is edited with a top-level `m.mentions.user_ids` `["@carol:s"]` and an `m.new_content` whose `m.mentions.user_ids` is `["@bob:s", "@carol:s"]`
- **THEN** the message's mentions are `["@bob:s", "@carol:s"]`

#### Scenario: Pending and embedded edits apply mentions
- **WHEN** an edit with `m.new_content.m.mentions.user_ids` `["@me:s"]` arrives before its target, or embedded in the target's `unsigned["m.relations"]["m.replace"]`
- **THEN** once the target is known its mentions are `["@me:s"]`

#### Scenario: Older edit does not change mentions
- **WHEN** an edit with ts 200 and mentions `["@bob:s"]` was applied, and then an edit with ts 100 and mentions `["@carol:s"]` arrives
- **THEN** the message's mentions stay `["@bob:s"]`

#### Scenario: Reply quote follows an edit's mentions
- **WHEN** a reply quote shows message `$orig` (loaded or not), and its sender edits `$orig` with `m.new_content.m.mentions.user_ids` `["@me:s"]`
- **THEN** the quote's mentions are `["@me:s"]`

#### Scenario: Caption edit of a media message
- **WHEN** an image message with body `pic` and url `mxc://s/img` is edited by its sender with an `m.new_content` of msgtype `m.image`, body `sunset` and url `mxc://s/img`
- **THEN** the message's content is `sunset` and its attachment's `mxc_url` is `mxc://s/img`

#### Scenario: Url edit of a media message
- **WHEN** an image message with url `mxc://s/img` is edited by its sender with an `m.new_content` of msgtype `m.image` and url `mxc://s/img2`
- **THEN** the message's attachment's `mxc_url` is `mxc://s/img2`

### Requirement: Redactions
In a tracked room, `m.room.redaction` of an unknown target SHALL be pending. In an untracked room, it SHALL never be pending (see Untracked rooms keep no pending events). A target that is already redacted is ignored. Redacting an edit event that was applied (the edit's sender matches the message's sender, and the message is neither a state message nor redacted) SHALL keep the message and revert it to its previous version: the newest remaining valid edit that is not redacted, otherwise the original content, formatted content, attachment and mentions. Otherwise the message MUST be left unchanged. Redacting a normal message SHALL set content `[Redacted]` (or `[Redacted: <reason>]`) and `was_redacted`, clear its attachment and mentions, as for a message that arrives redacted, and clear any applied edit (`edit_data` and the edit's id). An `m.sticker` target SHALL be redacted exactly like an `m.room.message` target, and lose its attachment. Redacting a reaction SHALL remove it, and delete the key when its list becomes empty.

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

#### Scenario: Redact an edit that changed mentions
- **WHEN** message `$h` with `m.mentions.user_ids` `["@bob:s"]` is edited by `$he` to mentions `["@me:s"]`, and then `$he` is redacted
- **THEN** `$h`'s mentions are `["@bob:s"]`

#### Scenario: Redact the newest edit restores the previous edit's mentions
- **WHEN** message `$h` is edited by `$e1` (ts 10, mentions `["@bob:s"]`) and `$e2` (ts 20, mentions `["@me:s"]`), and then `$e2` is redacted
- **THEN** `$h`'s mentions are `["@bob:s"]`

#### Scenario: Redaction clears mentions
- **WHEN** message `$h` with `m.mentions.user_ids` `["@bob:s"]` is redacted
- **THEN** `$h` has `was_redacted` set and no mentions
