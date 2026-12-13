## MODIFIED Requirements

### Requirement: Edit event
An edit SHALL send `{msgtype:<see Edit msgtype>, body:"* "+body, "m.new_content":<the text content>, "m.mentions":{user_ids:<new>}, "m.relates_to":{rel_type:"m.replace", event_id:<edit_data.id or id>}}`. `m.new_content` SHALL have no `m.relates_to`, even from a thread, and always the full `m.mentions` of the new text, `[]` when none. The top-level `m.mentions` SHALL always be present; `<new>` lists, in order, those users absent from the edited message's mentions (none unless a list).

#### Scenario: Edit body
- **WHEN** the user edits a message to `fixed`
- **THEN** the event body is `* fixed` and `m.new_content.body` is `fixed`

#### Scenario: Edit adds a mention
- **WHEN** the user edits a message with no mentions from `hi` to `hi @alice:s` (known display name)
- **THEN** the top-level `m.mentions.user_ids` is `["@alice:s"]` and `m.new_content.m.mentions.user_ids` is `["@alice:s"]`

#### Scenario: Edit keeps existing mentions
- **WHEN** the user edits a message whose mentions are `["@alice:s"]` to `hello @alice:s`
- **THEN** the top-level `m.mentions.user_ids` is `[]` and `m.new_content.m.mentions.user_ids` is `["@alice:s"]`

#### Scenario: Edit without mentions
- **WHEN** the user edits a message with no mentions to `fixed`
- **THEN** the top-level `m.mentions.user_ids` is `[]` and `m.new_content.m.mentions.user_ids` is `[]`, both serialized as JSON arrays

#### Scenario: Malformed edited-message mentions
- **WHEN** the edited message's mentions are not a list (for example a string) and the user edits it to `hi @alice:s`
- **THEN** the edit is sent with the top-level `m.mentions.user_ids` `["@alice:s"]`

#### Scenario: Edit from a thread
- **WHEN** the user edits a message from a thread buffer with root `$root`
- **THEN** `m.new_content` has no `m.relates_to`, and the top-level `m.relates_to` is `{rel_type:"m.replace", event_id:<edited id>}`

## ADDED Requirements

### Requirement: Edit msgtype
An edit without an attachment SHALL use the edited message's msgtype when it is `m.emote` or `m.notice`, both as the `msgtype` of `m.new_content` and of the outer `"* "` fallback. Any other msgtype, or none recorded, SHALL give `m.text`. An edit with an attachment keeps the msgtype rules of "Edit with an attachment".

#### Scenario: Edit of an emote
- **WHEN** the user edits a message of msgtype `m.emote` to `waves`
- **THEN** the outer content and `m.new_content` both have `msgtype` `m.emote`, the event body is `* waves` and `m.new_content.body` is `waves`

#### Scenario: Edit of a notice
- **WHEN** the user edits a message of msgtype `m.notice` to `build passed`
- **THEN** the outer content and `m.new_content` both have `msgtype` `m.notice`

#### Scenario: Edit of a message with another or no msgtype
- **WHEN** the user edits a message whose msgtype is `m.text`, an unknown string such as `org.example.custom`, or not recorded
- **THEN** the outer content and `m.new_content` both have `msgtype` `m.text`

#### Scenario: Attachment msgtype wins
- **WHEN** an edit carries an `image/png` attachment and the edited message's recorded msgtype is `m.notice`
- **THEN** `m.new_content` has `msgtype` `m.image` and the outer content has `msgtype` `m.text`, as in "Edit with an attachment"
