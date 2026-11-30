# Spec Delta

## MODIFIED Requirements

### Requirement: Replies
An `m.in_reply_to` relation SHALL set `replying_to` to the replied message (id = `in_reply_to.event_id`). The replied event is fetched asynchronously if not loaded, using its `m.replace` replacement when there is one and its sender matches the replied event's sender. A replacement from another sender MUST be ignored and the original event shown. A reply's mentions SHALL be only its own `m.mentions.user_ids`. A relation with `is_falling_back: true` MUST NOT be treated as a reply. A fetch that fails with HTTP 403 or 404 (`M_FORBIDDEN`, `M_NOT_FOUND`) is final and the reply SHALL show no preview. Any other failure SHALL keep the placeholder, and the next reply to the same event SHALL fetch it again.

#### Scenario: Thread fallback
- **WHEN** a thread message has `m.in_reply_to` with `is_falling_back: true`
- **THEN** it has no `replying_to`

#### Scenario: Async fetch
- **WHEN** the replied event is not loaded
- **THEN** the message renders with a placeholder reply, and the room re-renders once `GET /rooms/<r>/event/<id>` returns

#### Scenario: Fetched replacement from another sender
- **WHEN** the fetched replied event is from `@bob:s` with body `question`, and its bundled replacement is from `@mallory:s` with new body `hacked`
- **THEN** the reply quote shows sender `@bob:s` and content `question`

#### Scenario: Replied message's mentions are not inherited
- **WHEN** a reply with no `m.mentions` answers a loaded message whose `m.mentions.user_ids` is `["@me:s"]`
- **THEN** the reply's mentions are empty

#### Scenario: Fetched replied message's mentions are not inherited
- **WHEN** a reply with `m.mentions.user_ids` `["@carol:s"]` answers an unloaded message, and the fetched event has `m.mentions.user_ids` `["@me:s"]`
- **THEN** after the fetch the reply's mentions are exactly `["@carol:s"]`

#### Scenario: Reply to own message without explicit mention
- **WHEN** `@bob:s` replies to a message sent by `@me:s` and the reply has no `m.mentions`
- **THEN** the reply's mentions are empty

#### Scenario: Replied event forbidden or missing
- **WHEN** the fetch of the replied event fails with HTTP 403 or 404
- **THEN** the reply shows no reply preview

#### Scenario: Transient reply fetch failure
- **WHEN** the fetch of the replied event fails with a network error and another reply to the same event is processed later
- **THEN** the event is fetched again, and a success fills every waiting reply

### Requirement: Display names and effective ids
A member event from outside paginated history SHALL set the user's display name unless a newer member event already set it. A name learned from `joined_members` or from `GET /profile` is current: a later live member event replaces it, but a member event from history SHALL NOT. A history member event MAY set the name when none is known, or when the known name came from an older member event. When no name is known, it is fetched asynchronously from `GET /profile/<user>/displayname` and cached, falling back to the user id. A failed fetch SHALL NOT stop a later member event from supplying the name. A fetch that fails with HTTP 403 or 404 is final. Any other failure SHALL store no marker, and the name SHALL be fetched again no sooner than 60 seconds after the failure. A message's effective id for replying and reacting SHALL be `edit_data.id` when edited, otherwise `id`.

#### Scenario: React to edited message
- **WHEN** the user reacts to a message that was edited
- **THEN** the reaction targets the original event id

#### Scenario: Transient display-name failure
- **WHEN** a display-name fetch fails with a network error
- **THEN** no marker is stored, no new fetch starts within 60 seconds, and one starts afterwards when the name is needed
