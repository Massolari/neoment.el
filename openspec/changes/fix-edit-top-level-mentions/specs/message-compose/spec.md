# Spec Delta

## MODIFIED Requirements

### Requirement: Reply and thread relations
A reply SHALL add `m.relates_to.m.in_reply_to.event_id = <effective id>`. A thread message SHALL set `m.relates_to = {rel_type:"m.thread", event_id:<root>, is_falling_back:true}`. When it is a reply it SHALL instead set `m.in_reply_to` and omit `is_falling_back`. A reply SHALL add the replied message's sender to `m.mentions.user_ids` (after any body mentions, without duplicates), unless that sender is the current user. An edit of a reply SHALL keep that sender in `m.new_content.m.mentions` when the replied message is loaded. It SHALL be in the top-level `m.mentions` only when the edited version did not mention it (see Edit event).

#### Scenario: Reply to edited message
- **WHEN** replying to a message that was edited
- **THEN** `in_reply_to.event_id` is the original event id

#### Scenario: Reply mentions the replied-to sender
- **WHEN** the user replies `ok` to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Reply sender merged with body mentions
- **WHEN** the user replies `hi @alice:s` (known display name) to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@alice:s", "@bob:s"]`

#### Scenario: Replied-to sender already mentioned
- **WHEN** the user replies `hi @bob:s` (known display name) to a message from `@bob:s`
- **THEN** `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Reply to own message
- **WHEN** the user replies `ok` to their own message
- **THEN** the content has no `m.mentions`

#### Scenario: Thread message without reply
- **WHEN** the user sends `ok` in a thread without replying to a message
- **THEN** the content has no `m.mentions`

#### Scenario: Reply inside a thread
- **WHEN** the user replies `ok` to a message from `@bob:s` inside a thread
- **THEN** `m.relates_to` has `m.in_reply_to` and no `is_falling_back`, and `m.mentions.user_ids` is `["@bob:s"]`

#### Scenario: Edit of a reply
- **WHEN** the user edits their reply, whose mentions are `["@bob:s"]`, to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `[]`

#### Scenario: Edit of a reply that did not mention its sender
- **WHEN** the user edits their reply, whose mentions are empty, to a loaded message from `@bob:s`
- **THEN** `m.new_content.m.mentions.user_ids` is `["@bob:s"]` and the top-level `m.mentions.user_ids` is `["@bob:s"]`

### Requirement: Edit event
An edit SHALL send `{msgtype:"m.text", body:"* "+body, "m.new_content":<the text message content>, "m.mentions":{user_ids:<new>}, "m.relates_to":{rel_type:"m.replace", event_id:<edit_data.id or id>}}`. `m.new_content` holds the full `m.mentions` of the new text and no `m.relates_to`, even when sent from a thread. The top-level `m.mentions` SHALL always be present; `<new>` lists, in order, the users of `m.new_content.m.mentions` absent from the edited message's mentions, and may be `[]`.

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
- **THEN** the top-level `m.mentions.user_ids` is `[]` and `m.new_content` has no `m.mentions`

#### Scenario: Edit from a thread
- **WHEN** the user edits a message from a thread buffer with root `$root`
- **THEN** `m.new_content` has no `m.relates_to`, and the top-level `m.relates_to` is `{rel_type:"m.replace", event_id:<edited id>}`
