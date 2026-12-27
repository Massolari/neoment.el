# matrix-events Specification

## Purpose

Defines how incoming Matrix events become the room and message model: messages, edits, replies, threads, redactions, reactions, receipts, membership text and state. It also defines the derived rules the UI relies on.

## Requirements

### Requirement: Event deduplication and ordering
Within a room, an event whose `event_id` was already seen SHALL be ignored. Each batch SHALL be sorted by `origin_server_ts` before processing. After each event is handled, any pending edits, redactions or reactions waiting for it SHALL be processed.

#### Scenario: Duplicate event
- **WHEN** the same `event_id` arrives in two syncs
- **THEN** it is processed only once

#### Scenario: Reaction before target
- **WHEN** a reaction arrives before its target message, and the target arrives later
- **THEN** the reaction is attached to the target once the target is processed

### Requirement: Room account data and state events
The client SHALL apply:
- `m.fully_read` → `fully_read`
- `m.marked_unread` → `unread` (see Marked unread flag)
- `m.tag` → favourite / lowpriority
- `m.room.name` → name (the explicit name; a missing or empty `name` clears it, leaving the room unnamed)
- `m.room.topic` → topic
- `m.room.avatar` → `avatar_url`
- `m.room.tombstone` → `{body or "This room has been upgraded", replacement_room, sender}`
- `m.space.child` → `space_rooms` (see Space children)
- `m.typing` → `typing = user_ids`

#### Scenario: Tombstone without body
- **WHEN** an `m.room.tombstone` has no `body`
- **THEN** the tombstone body is `This room has been upgraded`

#### Scenario: Tombstone records its sender
- **WHEN** `@admin:s` sends an `m.room.tombstone` with `replacement_room` `!new:s`
- **THEN** the tombstone's replacement room is `!new:s` and its sender is `@admin:s`

#### Scenario: Empty name falls back to the alias
- **WHEN** a room with name `dev` and aliases `#dev:s` receives an `m.room.name` with an empty `name`
- **THEN** the room has no explicit name and its display name is `#dev:s`

### Requirement: Marked unread flag
The room's `unread` flag SHALL be set from `m.marked_unread` or the unstable `com.famedly.marked_unread` in the room's `account_data`: true when `content.unread` is `true`, false otherwise. When one account data batch holds both types, `m.marked_unread` SHALL win. Either type arriving in a room's timeline or state SHALL NOT change the flag.

#### Scenario: Stable type sets the flag
- **WHEN** a sync's room `account_data` holds `m.marked_unread` with `{"unread": true}`
- **THEN** the room is marked unread

#### Scenario: Unstable type sets the flag
- **WHEN** a sync's room `account_data` holds only `com.famedly.marked_unread` with `{"unread": true}`
- **THEN** the room is marked unread

#### Scenario: Stable type wins
- **WHEN** one sync's room `account_data` holds `com.famedly.marked_unread` with `{"unread": true}` and `m.marked_unread` with `{"unread": false}`, in either order
- **THEN** the room is not marked unread

#### Scenario: Timeline event is ignored
- **WHEN** another member's `m.marked_unread` event with `{"unread": true}` arrives in the room's timeline
- **THEN** the user's room is not marked unread

### Requirement: Canonical alias handling
`m.room.canonical_alias` SHALL set `aliases = [alias] + alt_aliases`, each shown on one trimmed line, ignoring blank entries. It MUST NOT change the room's explicit name. When it comes from a timeline, it SHALL also add a state message: `<sender> set the room aliases to <a, b>`, or `<sender> removed the room aliases` when the alias list is empty.

#### Scenario: Aliases removed
- **WHEN** a canonical alias event has no alias and no alt_aliases
- **THEN** a state message `<sender> removed the room aliases` is added

#### Scenario: Alias changed on an unnamed room
- **WHEN** a room without an explicit name has alias `#old:s` and a canonical alias event sets the alias to `#new:s`
- **THEN** its display name is `#new:s`

#### Scenario: Alias removed from an unnamed room
- **WHEN** a room without an explicit name has alias `#old:s` and a canonical alias event has no alias and no alt_aliases
- **THEN** its display name no longer is `#old:s` and comes from heroes or members instead

#### Scenario: Alias does not replace an explicit name
- **WHEN** a room named `dev` receives a canonical alias event with alias `#dev:s`
- **THEN** its display name stays `dev`

### Requirement: Read receipts
The room's read receipt, used for the current user's unread state, SHALL only take receipts from the current user on the main thread (`thread_id` missing or `"main"`), keeping the one with the highest `ts`. A local receipt SHALL always be replaced by one from the server. A receipt without `ts` SHALL move to its event and keep the previous ts. If `fully_read` is unset, it SHALL be set to the receipt's event. Member receipts (see Member read receipts) SHALL NOT change it.

#### Scenario: Thread receipt ignored
- **WHEN** a receipt has `thread_id` `$root`
- **THEN** the room's read receipt does not change

#### Scenario: Server replaces local receipt
- **WHEN** a local receipt with ts 2000 exists and a server receipt with ts 1000 arrives
- **THEN** the server receipt is kept

#### Scenario: Another member's receipt
- **WHEN** a receipt from `@bob:s` on the main thread arrives
- **THEN** the room's read receipt and unread state do not change

### Requirement: Message body and formatted content
`m.room.message` and `m.sticker` events without `content.body` SHALL be ignored, unless they carry `unsigned.redacted_because` (see Server-redacted messages). The message content SHALL be `body`. `formatted_content` SHALL be `formatted_body` when the format is `org.matrix.custom.html` and it is not `"* "`. A redacted event (`unsigned.redacted_because`) SHALL show the redaction text (see Redaction text format).

#### Scenario: Redacted by moderator
- **WHEN** a message's `redacted_because.sender` differs from the author
- **THEN** its content is `[Redacted by <moderator name>]`

### Requirement: Edit content replaces the message content
When the event is an edit (`m.relates_to.rel_type` is `m.replace`) and `m.new_content` is present with a string `body`, it SHALL replace both: the content is its `body`, and `formatted_content` is its own `formatted_body` only when its own `format` is `org.matrix.custom.html`. The outer `body`, `format` and `formatted_body`, which hold the edit's `"* "` fallback, MUST NOT be used. An edit whose `m.new_content` has no string `body` SHALL be ignored.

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

### Requirement: Edit content of fetched events
The rule in Edit content replaces the message content SHALL apply whether the edit was received live or came as the replacement of a fetched event; a bundled replacement without an `m.replace` relation SHALL be ignored and the fetched event shown as is. An `m.new_content` on an event that is not an `m.replace` MUST be ignored.

#### Scenario: Stray m.new_content ignored
- **WHEN** an image message with body `pic`, url `mxc://s/img` and mentions `["@bob:s"]` has no `m.replace` relation but an `m.new_content` with body `other`, url `mxc://s/other` and mentions `["@carol:s"]`
- **THEN** the message's content is `pic`, its mentions are `["@bob:s"]` and its attachment's `mxc_url` is `mxc://s/img`

#### Scenario: Bundled replacement without an m.replace relation
- **WHEN** a fetched replied event with body `question` has a bundled replacement whose content has an `m.new_content` but no `m.relates_to`
- **THEN** the reply quote shows `question` with the event's own mentions

### Requirement: Message mentions
Mentions SHALL come from `m.mentions.user_ids`, only when it is a list, keeping only its string elements (no mentions otherwise). When `m.new_content` replaces the content, mentions SHALL come from `m.new_content.m.mentions.user_ids` instead (empty when absent).

#### Scenario: Malformed mentions
- **WHEN** a message, a live edit's `m.new_content` or a fetched replacement's `m.new_content` has `m.mentions.user_ids` `5`, `true`, `false`, `"@me:s"` or `["@me:s", 5, null, "@bob:s"]`
- **THEN** the event is handled without error, and the mentions are empty, or `["@me:s", "@bob:s"]` for the list

### Requirement: Edit content attachment
When `m.new_content` replaces the content, the attachment SHALL come from `m.new_content`, with its own `msgtype`, when that gives a usable one, otherwise from the outer content.

#### Scenario: Fetched replacement with new mentions and attachment
- **WHEN** a reply answers an unloaded image message from `@bob:s` with `m.mentions.user_ids` `["@carol:s"]`, and the fetched event's bundled replacement from `@bob:s` has top-level `m.mentions.user_ids` `["@dan:s"]` and an `m.new_content` of msgtype `m.image` with url `mxc://s/new` and `m.mentions.user_ids` `["@carol:s", "@dan:s"]`
- **THEN** the reply quote's mentions are `["@carol:s", "@dan:s"]` and its attachment's `mxc_url` is `mxc://s/new`

#### Scenario: Fetched replacement without a usable attachment
- **WHEN** a fetched replied event's valid bundled replacement has a top-level image url `mxc://s/img` and an `m.new_content` of msgtype `m.image` with no usable url
- **THEN** the reply quote keeps the attachment with `mxc_url` `mxc://s/img`

### Requirement: Edit application
An `m.replace` relation SHALL change the target's content to `m.new_content`, set `edit_data = {id: target, timestamp}` and change the message's id to the edit event id, keeping the original key. This SHALL happen only if the edit is newer than the last one applied. A room SHALL always store a message under its effective id (the original event id), never under the id of an edit.

#### Scenario: Older edit ignored
- **WHEN** an edit with ts 100 arrives after an edit with ts 200 was applied
- **THEN** the content stays at the ts-200 version

#### Scenario: Edited message found by its original id
- **WHEN** message `$o` is edited by `$oe`
- **THEN** the message is stored under the key `$o`, not `$oe`, and a reaction to `$o` is applied to it

#### Scenario: Caption edit of a media message
- **WHEN** an image message with body `pic` and url `mxc://s/img` is edited by its sender with an `m.new_content` of msgtype `m.image`, body `sunset` and url `mxc://s/img`
- **THEN** the message's content is `sunset` and its attachment's `mxc_url` is `mxc://s/img`

#### Scenario: Url edit of a media message
- **WHEN** an image message with url `mxc://s/img` is edited by its sender with an `m.new_content` of msgtype `m.image` and url `mxc://s/img2`
- **THEN** the message's attachment's `mxc_url` is `mxc://s/img2`

### Requirement: Edit mentions
An applied `m.replace` edit SHALL set the target's mentions to `m.new_content.m.mentions.user_ids` (empty when absent; the edit's top-level `m.mentions` is never used).

#### Scenario: Edit adds a mention
- **WHEN** `@alice:s` sent a message with no `m.mentions`, and then edits it with an `m.new_content` whose `m.mentions.user_ids` is `["@me:s"]`
- **THEN** the message's mentions are `["@me:s"]`

#### Scenario: Edit removes mentions
- **WHEN** a message with `m.mentions.user_ids` `["@me:s"]` is edited by its sender with an `m.new_content` that has no `m.mentions`
- **THEN** the message's mentions are empty

#### Scenario: Edit mentions come from the new content
- **WHEN** a message with `m.mentions.user_ids` `["@bob:s"]` is edited with a top-level `m.mentions.user_ids` `["@carol:s"]` and an `m.new_content` whose `m.mentions.user_ids` is `["@bob:s", "@carol:s"]`
- **THEN** the message's mentions are `["@bob:s", "@carol:s"]`

#### Scenario: Older edit does not change mentions
- **WHEN** an edit with ts 200 and mentions `["@bob:s"]` was applied, and then an edit with ts 100 and mentions `["@carol:s"]` arrives
- **THEN** the message's mentions stay `["@bob:s"]`

#### Scenario: Reply quote follows an edit's mentions
- **WHEN** a reply quote shows message `$orig` (loaded or not), and its sender edits `$orig` with `m.new_content.m.mentions.user_ids` `["@me:s"]`
- **THEN** the quote's mentions are `["@me:s"]`

### Requirement: Pending and embedded edits
In a tracked room, edits to unknown targets SHALL be pending. In an untracked room, they SHALL be dropped (see Untracked rooms keep no pending events). Edits embedded in `unsigned["m.relations"]["m.replace"]` SHALL be processed too.

#### Scenario: Pending and embedded edits apply mentions
- **WHEN** an edit with `m.new_content.m.mentions.user_ids` `["@me:s"]` arrives before its target, or embedded in the target's `unsigned["m.relations"]["m.replace"]`
- **THEN** once the target is known its mentions are `["@me:s"]`

### Requirement: Edits of redacted messages are ignored
An edit whose target has `was_redacted` set MUST be ignored, whatever order the events arrive in.

#### Scenario: Edit after redaction ignored
- **WHEN** message `$s` is redacted and then an edit of `$s` with a later timestamp arrives
- **THEN** the content of `$s` stays `[Redacted]`, `was_redacted` stays set, its id stays `$s`, and the room is not marked as changed

#### Scenario: Pending redaction then history with an edit
- **WHEN** a redaction of unknown `$s` is pending, and a history page then delivers `$s` and a later edit of `$s`
- **THEN** after the page is handled the content of `$s` is `[Redacted]` and `was_redacted` is set

#### Scenario: Edit of an event redacted on arrival
- **WHEN** event `$s` arrives with `unsigned.redacted_because` and then an edit of `$s` arrives
- **THEN** `$s` has `was_redacted` set, it keeps its redaction text and its id stays `$s`

### Requirement: Edit validation
An `m.replace` edit MUST be ignored when its `sender` differs from the target message's sender, or when the target is a state message. An ignored edit leaves the target's content, id and `edit_data` unchanged. Pending edits and edits embedded in `unsigned["m.relations"]["m.replace"]` SHALL be checked the same way once the target is known, and a rejected pending edit SHALL stop waiting for its target.

#### Scenario: Edit from another sender ignored
- **WHEN** `@alice:s` sent a message with body `hello` and `@mallory:s` sends an `m.replace` of it with new body `hacked`
- **THEN** the message content stays `hello`, and its id and `edit_data` are unchanged

#### Scenario: Pending edit from another sender ignored
- **WHEN** an `m.replace` from `@mallory:s` arrives before its target, and the target then arrives from `@alice:s`
- **THEN** the target shows its original content and the edit no longer waits for it

#### Scenario: Embedded edit from another sender ignored
- **WHEN** a message from `@alice:s` arrives with an `unsigned["m.relations"]["m.replace"]` event from `@mallory:s`
- **THEN** the message shows its original content

#### Scenario: Edit of a state message ignored
- **WHEN** an `m.replace` from the same sender targets a membership or other state message
- **THEN** the state message is unchanged

#### Scenario: Edit from the same sender applied
- **WHEN** `@alice:s` edits their own message, before or after it arrives
- **THEN** the message shows the new content, as before this change

### Requirement: Reply relation and fetch
An `m.in_reply_to` relation SHALL set `replying_to` to the replied message (id = `in_reply_to.event_id`). A relation with `is_falling_back: true` MUST NOT be treated as a reply. The replied event SHALL be fetched asynchronously if not loaded.

#### Scenario: Thread fallback
- **WHEN** a thread message has `m.in_reply_to` with `is_falling_back: true`
- **THEN** it has no `replying_to`

#### Scenario: Async fetch
- **WHEN** the replied event is not loaded
- **THEN** the message renders with a placeholder reply, and the room re-renders once `GET /rooms/<r>/event/<id>` returns

### Requirement: Replacement of a fetched replied event
A fetched replied event SHALL be shown with its `m.replace` replacement when there is one and its sender matches the replied event's sender. A replacement from another sender MUST be ignored and the original event shown.

#### Scenario: Fetched replacement from another sender
- **WHEN** the fetched replied event is from `@bob:s` with body `question`, and its bundled replacement is from `@mallory:s` with new body `hacked`
- **THEN** the reply quote shows sender `@bob:s` and content `question`

### Requirement: Reply mentions
A reply's mentions SHALL be only its own `m.mentions.user_ids`.

#### Scenario: Replied message's mentions are not inherited
- **WHEN** a reply with no `m.mentions` answers a loaded message whose `m.mentions.user_ids` is `["@me:s"]`
- **THEN** the reply's mentions are empty

#### Scenario: Fetched replied message's mentions are not inherited
- **WHEN** a reply with `m.mentions.user_ids` `["@carol:s"]` answers an unloaded message, and the fetched event has `m.mentions.user_ids` `["@me:s"]`
- **THEN** after the fetch the reply's mentions are exactly `["@carol:s"]`

#### Scenario: Reply to own message without explicit mention
- **WHEN** `@bob:s` replies to a message sent by `@me:s` and the reply has no `m.mentions`
- **THEN** the reply's mentions are empty

### Requirement: Reply fetch failures
A fetch of a replied event that fails with HTTP 403 or 404 (`M_FORBIDDEN`, `M_NOT_FOUND`) is final and the reply SHALL show no preview. Any other failure SHALL keep the placeholder, and the next reply to the same event SHALL fetch it again.

#### Scenario: Replied event forbidden or missing
- **WHEN** the fetch of the replied event fails with HTTP 403 or 404
- **THEN** the reply shows no reply preview

#### Scenario: Transient reply fetch failure
- **WHEN** the fetch of the replied event fails with a network error and another reply to the same event is processed later
- **THEN** the event is fetched again, and a success fills every waiting reply

### Requirement: Message attachments
Messages with msgtype `m.image`, `m.file`, `m.audio` or `m.video`, and `m.sticker` events (as image), all with an mxc `content.url` or a usable `content.file` (see Encrypted file object), SHALL carry an attachment. The media download URL SHALL be `<hs>/_matrix/client/v1/media/download/<server>/<id>`. Video and location thumbnails SHALL come from `info.thumbnail_file` or `info.thumbnail_url`, and `thumbnail_info`.

#### Scenario: Image attachment
- **WHEN** an `m.image` has url `mxc://s/abc`
- **THEN** the attachment url is `<hs>/_matrix/client/v1/media/download/s/abc` and `mxc_url` is `mxc://s/abc`

#### Scenario: Encrypted image attachment
- **WHEN** an encrypted event is decrypted to an `m.image` with a usable `file` whose `url` is `mxc://s/enc`, `filename` `cat.png` and `info` `{w:640, h:480, size:10}`
- **THEN** its attachment has the `mxc_url` `mxc://s/enc`, that file name, size and dimensions, and is marked as encrypted

#### Scenario: Encrypted sticker
- **WHEN** an `m.sticker` has a usable `file` and no `url`
- **THEN** it has an image attachment that is marked as encrypted

### Requirement: Location attachments
`m.location` messages SHALL carry an attachment only when `content.geo_uri` is a string starting with `geo:lat,lon` (numeric `lat` and `lon`, optionally followed by `,altitude` or `;parameters`), regardless of `content.url`; any other `geo_uri` SHALL give no attachment. A location `geo:lat,lon` SHALL map to `https://maps.google.com/?q=lat,lon`.

#### Scenario: Location with geo_uri and no url
- **WHEN** an `m.location` message has `geo_uri` `geo:-23.5,46.6` and no `url`
- **THEN** it has a location attachment whose url is `https://maps.google.com/?q=-23.5,46.6`

#### Scenario: Location with url but no geo_uri
- **WHEN** an `m.location` message has `url` `mxc://s/l` and no `geo_uri`
- **THEN** it has no attachment

#### Scenario: Location geo_uri with altitude and parameters
- **WHEN** an `m.location` message has `geo_uri` `geo:1.5,-2,30;u=10`
- **THEN** it has a location attachment whose url is `https://maps.google.com/?q=1.5,-2`

#### Scenario: Location with an unusable geo_uri
- **WHEN** an `m.location` message has `geo_uri` `5`, `""`, `foo`, `geo:`, `geo:-,-` or `xgeo:1,2`
- **THEN** it has no attachment

#### Scenario: Edit with an unusable geo_uri keeps the location
- **WHEN** a location message with `geo_uri` `geo:1.5,2.5` is edited by its sender with an `m.new_content` of msgtype `m.location` and `geo_uri` `5` or `""`
- **THEN** the edit is applied and the message keeps its attachment with url `https://maps.google.com/?q=1.5,2.5`

### Requirement: Threads
`rel_type == "m.thread"` SHALL set `thread_root_id`. A root's `thread_replies_count` comes from `unsigned["m.relations"]["m.thread"].count`, which already includes the replies that existed when the server sent the root. A thread reply SHALL add one to the loaded root's count unless the root was stored in the same batch (sync response or history page) carrying a server count; in that case the count SHALL stay unchanged. A root without a server count SHALL count its loaded replies locally.

#### Scenario: New thread reply
- **WHEN** root `$r` with count 2 was loaded in an earlier batch and a new reply in thread `$r` arrives live
- **THEN** the count becomes 3

#### Scenario: Root and replies in the same live batch
- **WHEN** one sync batch contains root `$r` with count 2 and its two thread replies
- **THEN** the count stays 2

#### Scenario: Root and replies in a history page
- **WHEN** a paginated history page contains root `$r` with count 2 and its two thread replies
- **THEN** the count stays 2

#### Scenario: Replies loaded before their root
- **WHEN** a history page contains thread replies to `$r`, and a later, older page contains root `$r` with count 2
- **THEN** the count is 2

#### Scenario: Server without thread counts
- **WHEN** one batch contains root `$r` without `unsigned["m.relations"]["m.thread"]` and its two thread replies
- **THEN** the count is 2

### Requirement: Membership updates members and room names
`m.room.member` `join` from outside paginated history SHALL add a member, and `leave`/`ban` SHALL remove one. A `join` or `invite` SHALL update the target's display name in that room, following the display name rule: a string `displayname` sets it, and a missing or non-string `displayname` clears it. `leave`, `ban` and `knock` SHALL leave the room name unchanged.

#### Scenario: Display name removed
- **WHEN** `@bob:s` has display name `Bob` in room `!r:s`, no global profile name is known, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and no `displayname`
- **THEN** the text is `Membership: @bob:s removed their display name`, and the display name of `@bob:s` in `!r:s` is `@bob:s`

#### Scenario: Leave keeps the room name
- **WHEN** `@bob:s` has display name `Bob` in room `!r:s` and a `leave` without `displayname` arrives for `@bob:s` in `!r:s`
- **THEN** the text is `Membership: Bob left the room`, and the display name of `@bob:s` in `!r:s` is still `Bob`

### Requirement: Membership timeline text
Every membership event from a timeline, history `chunk` included, except an unchanged join (see Unchanged join), SHALL generate a state message `Membership: <target> <action>` using these actions:
- join, changed display name, changed avatar
- left, invite revoked / rejected, removed by, unbanned by, knock denied / retracted
- invited / re-invited / knock accepted
- banned / kicked and banned
- knocking / re-knocking

Other memberships SHALL produce no message.

#### Scenario: Kick
- **WHEN** a `leave` has prev `join` and the sender differs from the target
- **THEN** the text is `Membership: <target> was removed from the room by <sender>`

#### Scenario: Join without previous content
- **WHEN** a `join` has no `unsigned.prev_content`
- **THEN** the text is `Membership: <target> joined the room`

### Requirement: Membership text names and state blocks
Membership events from a state block SHALL produce no message (see State blocks add no timeline messages). `<target>` and any `by <sender>` in membership text SHALL use the display names in the event's room, after the event's own name update.

#### Scenario: Display name change
- **WHEN** a `join` has prev `join` with displayname A and new displayname B
- **THEN** the text is `Membership: B changed display name from A to B`

### Requirement: Unchanged join
A `join` whose previous membership is `join` and whose `displayname` and `avatar_url` both equal the previous ones (a display name that is absent or not a string counts as absent) SHALL produce no state message. Its display name in the room SHALL still be updated following the display name rule, and a live one SHALL still keep the target a member. When that update changes the display name stored for the room, the room SHALL be reported as changed so the new name is rendered.

#### Scenario: Profile re-sent without visible change
- **WHEN** a `join` for `@t:s` has prev `join` with the same displayname `T` and the same avatar_url
- **THEN** no membership message is added to the timeline, and `@t:s` is still a member

#### Scenario: Unchanged join still records the display name
- **WHEN** the display name of `@t:s` in room `!r:s` is unknown and a live `join` for `@t:s` in `!r:s` arrives with prev `join`, both with displayname `T` and no avatar_url
- **THEN** no membership message is added, and the display name of `@t:s` in `!r:s` is `T`
- **AND** the room is reported as changed

#### Scenario: Unchanged join with an already known name
- **WHEN** the display name of `@t:s` in room `!r:s` is already `T` and a `join` in `!r:s` for `@t:s` arrives with prev `join`, both with displayname `T`
- **THEN** no membership message is added and the room is not reported as changed

#### Scenario: Unchanged join in paginated history
- **WHEN** a `join` for `@t:s` with prev `join`, both with displayname `T`, comes from paginated history
- **THEN** it fills in the room display name of `@t:s` when neither a room nor a global profile name is known, but never replaces a room name stored with timestamp 0 (from `joined_members`)

### Requirement: Pending and repeated redactions
In a tracked room, `m.room.redaction` of an unknown target SHALL be pending. In an untracked room, it SHALL never be pending (see Untracked rooms keep no pending events). A redaction of a target that is already redacted SHALL be ignored.

#### Scenario: Pending redaction of a sticker
- **WHEN** a redaction of unknown `$st` arrives, and then sticker `$st` arrives
- **THEN** `$st` shows the redaction text, has `was_redacted` set and has no attachment

### Requirement: Redacting an edit
Redacting an edit event that was applied (the edit's sender matches the message's sender, and the message is neither a state message nor redacted) SHALL keep the message and revert it to its previous version: the newest remaining valid edit that is not redacted, otherwise the original content, formatted content, attachment and mentions. Otherwise the message MUST be left unchanged.

#### Scenario: Redact a foreign edit
- **WHEN** `@mallory:s` sends an `m.replace` of a message from `@alice:s` and then redacts that edit
- **THEN** the message from `@alice:s` is still in the room with its original content

#### Scenario: Redact an edit of a state message
- **WHEN** `@alice:s` sends an `m.replace` of her own membership event and then redacts that edit
- **THEN** the membership event is still in the room with its original content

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
- **WHEN** image message `$i` with url `mxc://s/a` is edited to url `mxc://s/b` by `$ie`, and then `$ie` is redacted
- **THEN** `$i` has the attachment with url `mxc://s/a`

#### Scenario: Redact an edit in a room that is not open
- **WHEN** an untracked room's last message `$h` was edited by `$he`, and then `$he` is redacted
- **THEN** `$h` is still stored, shows its original content, and has no `edit_data`

#### Scenario: Redact an edit that changed mentions
- **WHEN** message `$h` with `m.mentions.user_ids` `["@bob:s"]` is edited by `$he` to mentions `["@me:s"]`, and then `$he` is redacted
- **THEN** `$h`'s mentions are `["@bob:s"]`

#### Scenario: Redact the newest edit restores the previous edit's mentions
- **WHEN** message `$h` is edited by `$e1` (ts 10, mentions `["@bob:s"]`) and `$e2` (ts 20, mentions `["@me:s"]`), and then `$e2` is redacted
- **THEN** `$h`'s mentions are `["@bob:s"]`

### Requirement: Redacting a message
Redacting a normal message SHALL set its content to the redaction text (see Redaction text format) and `was_redacted`, clear its attachment and mentions, as for a message that arrives redacted, and clear any applied edit (`edit_data` and the edit's id). An `m.sticker` target SHALL be redacted exactly like an `m.room.message` target, and lose its attachment.

#### Scenario: Redaction after an edit
- **WHEN** message `$s` is edited by `$e` and then `$s` is redacted by its author
- **THEN** `$s` shows `[Redacted]`, its id is `$s` and it has no `edit_data`

#### Scenario: Redact a sticker
- **WHEN** a tracked room has sticker `$st` with an image `url`, and its author redacts `$st` with reason `oops`
- **THEN** the room is marked as changed, `$st` shows `[Redacted: oops]`, has `was_redacted` set and has no attachment

#### Scenario: Redaction clears mentions
- **WHEN** message `$h` with `m.mentions.user_ids` `["@bob:s"]` is redacted
- **THEN** `$h` has `was_redacted` set and no mentions

### Requirement: Redacting a reaction
Redacting a reaction SHALL remove it, and delete the key when its list becomes empty.

#### Scenario: Redact last reaction
- **WHEN** the only 👍 reaction on a message is redacted
- **THEN** the message has no `👍` key

### Requirement: Redaction text format
The text shown for a redacted message SHALL follow one rule, whether the redaction arrived live as an `m.room.redaction` event or with the message as `unsigned.redacted_because`. The text SHALL be `[Redacted]`, extended inside the brackets by any redactor name (see Redactor name in redaction text) and then any reason. When the redaction's `content.reason` is a non-empty string, `: <reason>` SHALL be added.

#### Scenario: Author redacts without reason
- **WHEN** an author redacts their own message, live or already redacted on the server, with no reason
- **THEN** the text is `[Redacted]`

#### Scenario: Author redacts with reason
- **WHEN** an author redacts their own message with reason `oops`
- **THEN** the text is `[Redacted: oops]`

#### Scenario: Empty reason ignored
- **WHEN** a redaction has reason `""`
- **THEN** the text has no `:` suffix

### Requirement: Redactor name in redaction text
When the redactor is known and is not the message's author, ` by <name>` SHALL be added to the redaction text, before any reason, where `<name>` is the redactor's display name. A redaction without a known redactor SHALL be treated as made by the author.

#### Scenario: Moderator redacts with reason
- **WHEN** a moderator named Mod redacts another user's message with reason `spam`
- **THEN** the text is `[Redacted by Mod: spam]`, live or already redacted on the server

#### Scenario: Moderator redacts live without reason
- **WHEN** a moderator named Mod redacts another user's message live, with no reason
- **THEN** the text is `[Redacted by Mod]`

### Requirement: Reactions
`m.reaction` with `m.annotation` SHALL add `{event_id, sender}` under `reactions[key]` of the target message. If the target is unknown, the reaction SHALL become pending in a tracked room and be dropped in an untracked room (see Untracked rooms keep no pending events). A reaction whose `event_id` is already listed under that key SHALL NOT be added again, and the room SHALL NOT be marked as changed.

#### Scenario: Two users react
- **WHEN** two users react 👍 to a message
- **THEN** `reactions["👍"]` has two entries

#### Scenario: Reaction re-delivered after the buffer is closed
- **WHEN** the reaction `$r` to the last message `$last` was applied while the buffer was open, the buffer is closed, and `$r` is delivered again
- **THEN** `reactions` of `$last` still lists `$r` once

### Requirement: Room tracking
A room SHALL be tracked while its room buffer or a thread buffer of it is open. An untracked room keeps only its last non-state message and drops events. Opening a buffer SHALL start tracking, clear messages and reload history. Closing the last such buffer SHALL stop tracking, keep only the last message, and clear `events`, `pending_events` and `prev_batch`. The kept message SHALL stay stored under its effective id, so relations that target it still apply after the buffer is closed.

#### Scenario: Untracked room receives messages
- **WHEN** an untracked room receives 3 messages in one sync
- **THEN** only the newest non-state message is kept

#### Scenario: Closing a buffer keeps an edited message under its original id
- **WHEN** the last message `$o` was edited by `$oe` and the room buffer is closed
- **THEN** the only kept message is stored under `$o`, and a later reaction to `$o` is applied to it instead of going pending

#### Scenario: An open thread buffer keeps the room tracked
- **WHEN** the room buffer is closed while a thread buffer of the same room is still open
- **THEN** the room stays tracked and keeps its messages and raw events until that thread buffer is closed too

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

### Requirement: Untracked rooms redact reactions on the kept message
An untracked room that receives a redaction of a reaction listed on its kept message SHALL remove that reaction as a tracked room does (see Redacting a reaction), deleting its key when the list becomes empty, and SHALL mark the room as changed. A redaction of an id that is not listed SHALL leave the reactions unchanged.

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

### Requirement: Untracked rooms remember recent event ids
An untracked room keeps no raw events, so to ignore duplicates it SHALL remember the ids of the 256 most recent events it handled, dropping the oldest first. With each id it SHALL remember the event's numeric `origin_server_ts`, if any, within the same bound and not saved to disk. That memory SHALL be cleared when the room starts being tracked, so history loaded on open is not ignored. On untrack it SHALL start with the newest events (by `origin_server_ts`) handled while tracked.

#### Scenario: Duplicate event in an untracked room
- **WHEN** an untracked room whose kept message is `$last` receives the reaction `$r` to `$last` in two syncs
- **THEN** `$last` lists `$r` once, and the second delivery does not mark the room as changed

#### Scenario: Untracked room forgets old ids
- **WHEN** an untracked room handled more than 256 events after `$e`
- **THEN** it no longer needs to remember `$e`, and memory per room stays bounded

#### Scenario: Message re-delivered after the buffer is closed
- **WHEN** the message `$m` was handled while the buffer was open, the buffer is closed, and `$m` is delivered again
- **THEN** the second delivery is ignored: it does not mark the room as changed and does not add `$m` as a notification candidate again

#### Scenario: Opening a buffer does not ignore history
- **WHEN** an untracked room handled the event `$e`, and the buffer is then opened and history delivers `$e`
- **THEN** `$e` is processed and shown in the room

#### Scenario: Timestamp of a remembered event
- **WHEN** an untracked room handled the reaction `$r` sent at 09:05, or handled it while its buffer was open and the buffer was then closed
- **THEN** the timestamp of `$r` is still known to be 09:05

### Requirement: Relations without a target id are ignored
An `m.room.redaction` whose target id (top-level `redacts`, otherwise `content.redacts`) is missing or is not a non-empty string SHALL be ignored. The same SHALL hold for an `m.replace` edit or an `m.annotation` reaction whose `m.relates_to.event_id` is missing or is not a non-empty string. An ignored relation MUST NOT be added to `pending_events`, MUST NOT change any message, cached reply quote or notification candidate, and the room SHALL NOT be marked as changed.

#### Scenario: Redaction without redacts in a tracked room
- **WHEN** a tracked room receives an `m.room.redaction` with no top-level `redacts` and no `content.redacts`
- **THEN** `pending_events` stays empty, no message changes, and the room is not marked as changed

#### Scenario: Redaction with a non-string redacts
- **WHEN** a tracked room receives an `m.room.redaction` whose `content.redacts` is a number
- **THEN** no error is signaled, `pending_events` stays empty, and the room is not marked as changed

#### Scenario: Top-level redacts still wins
- **WHEN** a tracked room has message `$m` and receives an `m.room.redaction` with top-level `redacts` `$m` and no `content.redacts`
- **THEN** `$m` shows `[Redacted]` and has `was_redacted` set

#### Scenario: Edit without a target id
- **WHEN** a tracked room receives an `m.replace` edit whose `m.relates_to` has no `event_id`
- **THEN** `pending_events` stays empty and the room is not marked as changed

#### Scenario: Reaction without a target id
- **WHEN** a tracked room receives an `m.annotation` reaction whose `m.relates_to` has no `event_id`
- **THEN** `pending_events` stays empty and the room is not marked as changed

### Requirement: Invalid reply and edit target ids change nothing
A message whose `m.relates_to.m.in_reply_to.event_id` is not a non-empty string SHALL be shown without a quote: no reply quote is cached and no event is fetched for it. A redaction of a stored `m.replace` edit whose `event_id` is missing or is not a non-empty string SHALL change nothing and report no change.

#### Scenario: Reply with an invalid in_reply_to id
- **WHEN** a tracked room receives a message whose `m.in_reply_to.event_id` is a number or an empty string
- **THEN** no error is signaled, the message is shown without a quote, and no event is fetched

#### Scenario: Redaction of an edit without a valid target
- **WHEN** a tracked room has stored an `m.replace` edit whose `event_id` is missing or invalid and receives a redaction of that edit
- **THEN** the redaction reports no change and no message is reverted or redacted

### Requirement: Untracked rooms do not resolve replies
Replies are resolved only in tracked rooms (see Reply relation and fetch): a reply processed in an untracked room SHALL have no `replying_to`. It MUST NOT send `GET /rooms/<r>/event/<id>` and MUST NOT add to the reply cache, even when the replied event was fetched or failed before. The message itself SHALL still be stored, update the room list preview and be a notification candidate as any other message. Opening the buffer reloads history as a tracked room, which resolves the reply.

#### Scenario: Reply in an untracked room
- **WHEN** an untracked room receives a reply `$reply` to the unloaded event `$orig`
- **THEN** no request to `/rooms/<r>/event/$orig` is sent, the reply cache has no entry for `$orig`, and the stored `$reply` has no `replying_to`

#### Scenario: Untracked reply still updates the preview and notifies
- **WHEN** an untracked room receives a reply from another user with body `answer`
- **THEN** the room's last message is that reply with content `answer`, and it is a notification candidate

#### Scenario: Reply quote after opening the room
- **WHEN** an untracked room received a reply `$reply` to `$orig`, and the room is then tracked and history delivers `$reply` again
- **THEN** `$reply` has a placeholder reply to `$orig` and `GET /rooms/<r>/event/$orig` is sent

#### Scenario: Earlier failed fetch is not retried while untracked
- **WHEN** a fetch of `$orig` failed transiently while the room was tracked, the buffer is closed, and a new reply to `$orig` arrives
- **THEN** no new request for `$orig` is sent

### Requirement: Derived room rules
The client SHALL derive:
- **display name**: the explicit name if the room has one; otherwise the first alias (the canonical alias, else the first `alt_aliases` entry); otherwise the name from `summary` heroes; otherwise up to 2 other members' names joined by `", "`, plus `" and <n> others"`; otherwise `Empty room`
- **space name**: `<Space>/<Room>`
- **is space**: `space_rooms` is non-empty
- **room's space**: the first space that lists it (cached)
- **membership**: the user is in `members`

#### Scenario: Unnamed room with three other members
- **WHEN** a room has no name, no alias and no heroes, and members Alice, Bob, Carol besides the user
- **THEN** its display name is `Alice, Bob and 1 others`

#### Scenario: Unnamed room with an alias
- **WHEN** a room has no explicit name, aliases `#dev:s` and `#alt:s`, and heroes Alice and Bob
- **THEN** its display name is `#dev:s`

#### Scenario: Explicit name wins over alias
- **WHEN** a room has explicit name `Dev chat` and alias `#dev:s`
- **THEN** its display name is `Dev chat`

### Requirement: Unread room rule
A room SHALL be unread when `unread` is set manually, or when it has unread activity and neither the read receipt nor `fully_read` is at or after it. A marker SHALL be at or after the unread activity when it points at the same event, or when its event is loaded with a timestamp greater than or equal to the unread activity's.

#### Scenario: Unread with zero counts
- **WHEN** notification counts are 0 and neither the receipt nor fully_read is at or after the unread activity
- **THEN** the room is unread

#### Scenario: Marker on the same event
- **WHEN** the read receipt or fully_read points at the unread activity event
- **THEN** the room is read

#### Scenario: Receipt on a later event
- **WHEN** another client moved the user's receipt to a loaded state event newer than the unread activity
- **THEN** the room is read

#### Scenario: Older receipt
- **WHEN** the receipt points at a loaded event older than the unread activity and fully_read is not at or after it
- **THEN** the room is unread

#### Scenario: No unread activity
- **WHEN** the room has no unread activity and `unread` is not set
- **THEN** the room is read

#### Scenario: Manually marked unread
- **WHEN** `unread` is set and the receipt is on the unread activity
- **THEN** the room is unread

### Requirement: Loaded read marker events
For the unread rule, an event held as pending SHALL count as loaded, and so SHALL an event an untracked room remembers with its timestamp (see "Untracked rooms remember recent event ids"). A loaded event's timestamp SHALL be taken from its own event, including for edit events.

#### Scenario: Receipt on an edit event
- **WHEN** the receipt or fully_read points at a loaded edit event newer than the unread activity, whose edited message is older
- **THEN** the room is read

#### Scenario: Fully read event is pending
- **WHEN** fully_read points at a reaction held as pending whose `origin_server_ts` is later than the unread activity's timestamp, and the receipt is not at or after the unread activity
- **THEN** the room is read

### Requirement: Read marker events that are not loaded
When the receipt's event is not loaded, the event timestamp recorded with the receipt SHALL be compared, else the receipt's `ts`. When the `fully_read` event is not loaded, the kept fully-read timestamp SHALL be compared. A `fully_read` event that is not loaded and has no kept timestamp SHALL NOT count.

#### Scenario: Receipt event not loaded
- **WHEN** the receipt points at an event that is not loaded and its `ts` is later than the unread activity's timestamp
- **THEN** the room is read

#### Scenario: Marker moved back, then unloaded
- **WHEN** the user moved the receipt back to a loaded event older than the unread activity, the server echoed it with a later `ts`, and the event is no longer loaded
- **THEN** the room is unread

#### Scenario: Fully read event not loaded
- **WHEN** fully_read points at an event that is not loaded and has no kept timestamp, and the receipt is not at or after the unread activity
- **THEN** the room is unread

#### Scenario: Fully read event no longer loaded but its timestamp was kept
- **WHEN** fully_read points at a reaction that is no longer loaded, its kept timestamp is later than the unread activity's timestamp, and the receipt is not at or after the unread activity
- **THEN** the room is read

### Requirement: Kept fully-read timestamp
A room SHALL keep the `origin_server_ts` of its `fully_read` event, tied to that event id, once the event is known. It SHALL be recorded when `fully_read` is set and the event is loaded, pending or remembered by an untracked room, and when the event arrives later in any timeline, history page, state block or released pending event. Setting `fully_read` to another id SHALL drop the kept timestamp. It SHALL survive closing the room buffer. A non-numeric `origin_server_ts` SHALL NOT be kept.

#### Scenario: Recorded when the marker moves to a loaded event
- **WHEN** `fully_read` is set to `$r`, a loaded reaction sent at 09:05
- **THEN** the room keeps 09:05 as the timestamp of `$r`

#### Scenario: Recorded when the marker moves to a pending event
- **WHEN** a reaction `$r` sent at 09:05 is held as pending and `fully_read` is then set to `$r`
- **THEN** the room keeps 09:05 as the timestamp of `$r`

#### Scenario: Recorded when the event arrives after the marker
- **WHEN** a sync sets `fully_read` to `$r` in its account data and `$r`, sent at 09:05, arrives in the same sync's timeline
- **THEN** the room keeps 09:05 as the timestamp of `$r`, also when the room is not tracked

#### Scenario: Recorded when the event arrives in a state block or a history page
- **WHEN** `fully_read` is `$s` with no kept timestamp and `$s`, sent at 09:05, then arrives in a sync's state block or in a history page
- **THEN** the room keeps 09:05 as the timestamp of `$s`

#### Scenario: Marker moves to an event remembered by an untracked room
- **WHEN** an untracked room handled the reaction `$r`, sent at 09:05, in one sync (or handled it while its buffer was open, then the buffer was closed), and a later sync moves `fully_read` to `$r`, delivering `$r` again or not at all
- **THEN** the room keeps 09:05 as the timestamp of `$r`

#### Scenario: Marker moves to an unknown event
- **WHEN** the room keeps a timestamp for `$r` and `fully_read` is set to `$x`, which is neither loaded nor pending
- **THEN** the room keeps no fully-read timestamp

#### Scenario: Marker set from the read receipt
- **WHEN** `fully_read` is unset and is taken from a receipt on `$e` that records the event timestamp 09:05
- **THEN** the room keeps 09:05 as the timestamp of `$e`

#### Scenario: Survives closing the buffer
- **WHEN** the room keeps a timestamp for `$r` and its last buffer is closed
- **THEN** the room still keeps that timestamp for `$r`, also when the `m.fully_read` account data for `$r` is delivered again afterwards

### Requirement: Ordering and last activity
Messages SHALL be sorted by ascending `timestamp`, and on a tie by larger `age` first. Last activity SHALL update when the timestamp is greater, or equal with a smaller `age`. Unread activity SHALL follow the same rule but only for messages and stickers that are not sent by the user and not thread replies. In a `limited` sync timeline, other users' thread replies SHALL also count.

#### Scenario: Timestamp tie
- **WHEN** two messages share a timestamp with ages 500 and 100
- **THEN** the age-500 message is ordered first

#### Scenario: Own message
- **WHEN** the room is read and a message sent by the user arrives, from neoment or another device
- **THEN** last activity moves to the message, unread activity does not, and the room stays read

#### Scenario: Thread reply
- **WHEN** the room is read and another user's thread reply arrives
- **THEN** last activity moves to the reply, unread activity does not, and the room stays read

#### Scenario: Thread reply after a gap
- **WHEN** a `limited` sync timeline holds another user's thread reply
- **THEN** both last activity and unread activity move to it, and the room is unread

#### Scenario: Main timeline message from another user
- **WHEN** another user's message that is not a thread reply arrives after the receipt
- **THEN** both last activity and unread activity move to it, and the room is unread

### Requirement: Per-room display names
Display names SHALL be kept per room. A member event from outside paginated history SHALL set the user's display name in its room unless a newer member event already set it there.

#### Scenario: Different names in two rooms
- **WHEN** a sync delivers a `join` for `@bob:s` with displayname `Bob A` in `!a:s`, and later a `join` for `@bob:s` with displayname `Bob B` in `!b:s`
- **THEN** the display name of `@bob:s` is `Bob A` in `!a:s` and `Bob B` in `!b:s`

### Requirement: Display names from joined_members
A name learned from `joined_members` SHALL be current for that room: it replaces any name the room had, except one set by a live member event processed after the request started; a later live member event replaces it, but a member event from history SHALL NOT.

#### Scenario: joined_members replaces a history name
- **WHEN** a history page set the name `Bob1` for `@bob:s` in `!r:s`, and `GET /rooms/!r:s/joined_members` then returns `@bob:s` with `display_name` `Bob2`
- **THEN** the display name of `@bob:s` in `!r:s` is `Bob2`

#### Scenario: joined_members keeps a live rename in flight
- **WHEN** `GET /rooms/!r:s/joined_members` is in flight, a sync then delivers a `join` for `@bob:s` with displayname `Bob2`, and the response returns `@bob:s` with `display_name` `Bob1`
- **THEN** the display name of `@bob:s` in `!r:s` is `Bob2`

### Requirement: Display names from history
A history member event MAY set the room name when the known one came from an older member event, or when none is known in that room and no global profile name is known for the user. A cleared name SHALL follow the same ordering as a set one.

#### Scenario: Profile name beats a history name in an empty room
- **WHEN** the profile name of `@bob:s` is `Bob2`, `!r:s` has no name for `@bob:s`, and a history page delivers a `join` for `@bob:s` with displayname `Bob1`
- **THEN** the display name of `@bob:s` is `Bob2`, in `!r:s` too

#### Scenario: Older removal in history
- **WHEN** `@bob:s` has display name `Bob2` in `!r:s` from a sync at ts 2000, and a history page delivers a `join` for `@bob:s` at ts 100 without `displayname`
- **THEN** the display name of `@bob:s` in `!r:s` is still `Bob2`

### Requirement: Display name lookup
The display name of a user in a room SHALL be the room name when set; otherwise the global profile name; otherwise the user id. Outside a room context the display name SHALL be the global profile name, otherwise the user id.

#### Scenario: Global profile name as fallback
- **WHEN** room `!r:s` has no name for `@bob:s` and `GET /profile/@bob:s/displayname` returned `Bob Global`
- **THEN** the display name of `@bob:s` in `!r:s` is `Bob Global`

#### Scenario: Another room's name is not used
- **WHEN** `@bob:s` has display name `Bob A` in `!a:s`, and `!b:s` has no name for `@bob:s` and the profile fetch failed with 404
- **THEN** the display name of `@bob:s` in `!b:s` is `@bob:s`

### Requirement: Global profile names from member events
A member event from outside paginated history SHALL keep the global profile names fresh. For another user it SHALL forget a cached global name that differs from the event's name. For the user's own id it SHALL keep the cached name and, when the event renamed the user (no previous content, or a different previous `displayname`) to a name differing from it, fetch the profile name again (deduplicated, with retry cooldown). A member event SHALL NOT set a global name, as it may be a room nickname.

#### Scenario: Own rename from another client
- **WHEN** the user's profile name `Old Me` is cached and a sync delivers a `join` for the user's own id with displayname `New Me` and previous displayname `Old Me`
- **THEN** the profile name is fetched again, the room-list header shows `Old Me` meanwhile, and once the fetch returns `New Me` it shows `New Me`

#### Scenario: Own room nickname does not become the global name
- **WHEN** the user's profile name `Me` is cached, the profile endpoint returns `Me`, and a sync delivers a `join` for the user's own id in `!r:s` with displayname `Captain`
- **THEN** the user's name in `!r:s` is `Captain`, and the room-list header and rooms without a room name for the user show `Me`, never the user id, even when the profile fetch fails

#### Scenario: Own avatar change in a room with a nickname
- **WHEN** the user's profile name `Me` is cached and a sync delivers a `join` for the user's own id in `!r:s` with displayname `Captain` and previous displayname `Captain`
- **THEN** no profile fetch is made and the room-list header shows `Me`

#### Scenario: Removal forgets a stale profile name
- **WHEN** the profile name `Bob` of `@bob:s` is cached, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and no `displayname`
- **THEN** the display name of `@bob:s` in `!r:s` is `@bob:s` until a new profile fetch returns a name, and the profile is fetched again

### Requirement: Global profile name fetch
When no global profile name is known, it SHALL be fetched asynchronously from `GET /profile/<user>/displayname` and cached client-wide. A failed fetch SHALL NOT stop a later member event from supplying the room name. A fetch that fails with HTTP 403 or 404 is final. Any other failure SHALL store no marker, and the name SHALL be fetched again no sooner than 60 seconds after the failure.

#### Scenario: Transient display-name failure
- **WHEN** a display-name fetch fails with a network error
- **THEN** no marker is stored, no new fetch starts within 60 seconds, and one starts afterwards when the name is needed

### Requirement: Effective message id
A message's effective id for replying and reacting SHALL be `edit_data.id` when edited, otherwise `id`.

#### Scenario: React to edited message
- **WHEN** the user reacts to a message that was edited
- **THEN** the reaction targets the original event id

### Requirement: Room context for display names
Every display name shown for something that belongs to a room (timeline, state texts, room names, room list, room info, reactions, compose, notifications) SHALL be that user's display name in that room. An invited room SHALL use the names from its stripped member state. The user's own name in the room-list header is shown outside a room context.

#### Scenario: Timeline uses the room name
- **WHEN** `@bob:s` is `Bob A` in `!a:s` and `Bob B` in `!b:s`, and `@bob:s` sends a message in `!a:s`
- **THEN** the room buffer of `!a:s` shows `Bob A` in the margin, and a desktop notification for it has the sender `Bob A`

#### Scenario: Room name from members
- **WHEN** a direct room `!d:s` has no name, alias or heroes, and its other member `@bob:s` is `Bobby` in `!d:s` and `Bob` in another room with a newer member event
- **THEN** the display name of `!d:s` is `Bobby`

#### Scenario: Left room message
- **WHEN** a sync reports that `@mod:s` (`Moderator` in `!r:s`) removed the user from `!r:s`
- **THEN** the acknowledgement text says the user was removed from the room by `Moderator`

### Requirement: Server-redacted messages
A message event that arrives already redacted (`unsigned.redacted_because`, typically with empty `content`) through sync, history or a single-event fetch SHALL become a message, with the redacted content described in Message body and formatted content. It SHALL be marked `was_redacted` and carry no attachment, exactly like a message redacted live. When `redacted_because` has no sender, the redaction is treated as made by the author (see Redactor name in redaction text).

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

### Requirement: Server-redacted messages are not activity
A server-redacted message SHALL NOT update the room's last or unread activity. It is also not used as desktop-notification text (see `desktop-notifications`).

#### Scenario: Not activity
- **WHEN** a server-redacted message from another user arrives after message `$a`
- **THEN** the room's last and unread activity stay at `$a`

### Requirement: Replies to redacted messages
When the asynchronously fetched replied event carries `unsigned.redacted_because`, it SHALL fill the reply as a redacted message (see Message body and formatted content) and SHALL NOT be treated as unavailable, even though its `content` is empty. A bundled `m.replace` on a redacted fetched event SHALL be ignored.

#### Scenario: Reply to a redacted message
- **WHEN** the fetched replied event has empty `content` and `unsigned.redacted_because`
- **THEN** the reply keeps its `replying_to`, whose content is `[Redacted]` or `[Redacted by <name>]` and which is marked `was_redacted`

#### Scenario: Replied event unavailable
- **WHEN** the fetch fails, or returns an event with no `content` and no `unsigned.redacted_because`
- **THEN** the reply has no `replying_to`

### Requirement: History pages keep current state
State events from a paginated history page (both `chunk` and `state` of `GET /rooms/<r>/messages`) SHALL NOT change the room's current state: `name`, `topic`, `avatar_url`, `tombstone`, `aliases`, `members` or `space_rooms`. A display name from history SHALL never replace a newer one. Events from `/sync` and `GET /rooms/<r>/state` are applied as before.

#### Scenario: Older name in history
- **WHEN** a sync sets the room name to `New` and a history page then delivers an older `m.room.name` with name `Old`
- **THEN** the room name is still `New`

#### Scenario: Topic and avatar in history
- **WHEN** the room has topic `T2` and avatar `mxc://s/a2`, and a history page delivers older `m.room.topic` `T1` and `m.room.avatar` `mxc://s/a1`
- **THEN** the topic is still `T2` and the avatar is still `mxc://s/a2`

#### Scenario: Tombstone in history
- **WHEN** a room has no tombstone and a history page delivers an `m.room.tombstone`
- **THEN** the room still has no tombstone

#### Scenario: Space child in history
- **WHEN** a history page delivers an `m.space.child` with content for `!child:s`
- **THEN** `!child:s` is not added to `space_rooms`

#### Scenario: Alias in history does not name an unnamed room
- **WHEN** a room has no name and no aliases, and a history page delivers a canonical alias event with alias `#old:s`
- **THEN** the room name is still the room id

#### Scenario: Older display name in history
- **WHEN** `@bob:s` has display name `Bob2` from a sync at ts 2000, and a history page delivers a `join` for `@bob:s` at ts 100 with displayname `Bob1`
- **THEN** the display name of `@bob:s` is still `Bob2`

#### Scenario: Fetched display name beats history
- **WHEN** the display name `Bob2` of `@bob:s` was learned from `joined_members` or `GET /profile`, and a history page then delivers a `join` for `@bob:s` at ts 100 with displayname `Bob1`
- **THEN** the display name of `@bob:s` is still `Bob2`

#### Scenario: Live member event replaces a fetched display name
- **WHEN** the display name `Bob Global` of `@bob:s` was learned from `GET /profile`, and a sync then delivers a `join` for `@bob:s` with displayname `Bob Room` and a server timestamp older than the fetch
- **THEN** the display name of `@bob:s` is `Bob Room`

#### Scenario: Sync still applies state
- **WHEN** a history page delivers `m.room.name` `Old`, and a sync then delivers `m.room.name` `New`
- **THEN** the room name is `New`

### Requirement: History pages still add timeline text
Events in the `chunk` of a paginated history page SHALL still add their timeline state messages (room state text, canonical alias text, membership text); events in its `state` SHALL add none.

#### Scenario: Older aliases in history
- **WHEN** the room has aliases `#new:s` and a history page delivers an older canonical alias event with alias `#old:s`
- **THEN** the aliases are still `#new:s`, and the state message `<sender> set the room aliases to #old:s` is in the timeline

#### Scenario: Old leave in history
- **WHEN** `@bob:s` is a member and a history page delivers an older `leave` for `@bob:s`
- **THEN** `@bob:s` is still a member, and the `Membership: … left the room` message is in the timeline

#### Scenario: Old join in history
- **WHEN** `@carol:s` is not a member and a history page delivers an older `join` for `@carol:s`
- **THEN** `@carol:s` is still not a member, and the `Membership: … joined the room` message is in the timeline

### Requirement: Edits carry attachments
When an applied `m.replace` edit has an `m.new_content` whose `msgtype` is an attachment type (image, video, audio, file or location) with an mxc `url` or a usable `file` (or, for a location, a `geo_uri` of the form `geo:lat,lon` as defined in Location attachments), the target message's attachment SHALL become the one it describes, built as for a normal message of that type. This SHALL hold for live, pending and embedded (`unsigned["m.relations"]["m.replace"]`) edits.

#### Scenario: Notice edited into a video
- **WHEN** an `m.notice` message `$n` from `@alice:s` is edited by `@alice:s` with `m.new_content` of `msgtype` `m.video`, `url` `mxc://s/vid`, `filename` `video.mp4` and `info` `{duration: 12000, w: 480, h: 864, size: 2726771, mimetype: "video/mp4"}`
- **THEN** message `$n` has a video attachment with that url, duration, size and mimetype, and its content is the edit's `body`

#### Scenario: Edit embedded in the original event
- **WHEN** the original event arrives with an `unsigned["m.relations"]["m.replace"]` from the same sender whose `m.new_content` is a video
- **THEN** the message has the video attachment

#### Scenario: Pending edit with an attachment
- **WHEN** an edit with a video `m.new_content` arrives before its target, and the target then arrives from the same sender
- **THEN** the target has the video attachment

#### Scenario: Encrypted edit with a new file
- **WHEN** an encrypted image message is edited by a decrypted edit whose `m.new_content` is an `m.file` with a usable `file`
- **THEN** the message has the encrypted file attachment of the edit

### Requirement: Edits keep or ignore attachments
An edit whose `m.new_content` has no attachment MUST leave the target's existing attachment unchanged. An edit that is ignored (other sender, state target, redacted target, older edit) MUST NOT change the attachment.

#### Scenario: Text edit keeps the attachment
- **WHEN** a message with an image attachment is edited with a plain `m.text` `m.new_content`
- **THEN** the message shows the new text and keeps its image attachment

#### Scenario: Ignored edit does not add an attachment
- **WHEN** `@mallory:s` sends an `m.replace` with a video `m.new_content` for a text message from `@alice:s`
- **THEN** the message has no attachment

### Requirement: Location messages have an attachment
A message with `msgtype` `m.location` and a `geo_uri` of the form `geo:lat,lon` (as defined in Location attachments) SHALL have a location attachment, even though it has no `url`.

#### Scenario: Regular location message
- **WHEN** a message with `msgtype` `m.location` and `geo_uri` `geo:1.5,2.5` arrives
- **THEN** it has a location attachment whose url is `https://maps.google.com/?q=1.5,2.5`

#### Scenario: Message edited into a location
- **WHEN** a text message is edited by its sender with an `m.new_content` of `msgtype` `m.location` and `geo_uri` `geo:1.5,2.5`
- **THEN** the message has the location attachment

### Requirement: Room state timeline text
`m.room.name`, `m.room.topic`, `m.room.avatar` and `m.room.tombstone` events from a timeline SHALL add a state message in the alias text style, where `<sender>` is the sender's display name: `<sender> set the room name to <name>`, `<sender> set the room topic to <topic>` (both on one trimmed line), `<sender> changed the room avatar`, `<sender> upgraded the room`. A missing or blank name or topic, or a missing or empty avatar `url`, SHALL give `<sender> removed the room name|topic|avatar`.

#### Scenario: Room renamed
- **WHEN** Alice sends an `m.room.name` with name `Dev` in a sync timeline of a tracked room
- **THEN** the timeline has the state message `Alice set the room name to Dev`, and the room name is `Dev`

#### Scenario: Room name removed
- **WHEN** Alice sends an `m.room.name` with an empty `name`
- **THEN** the state message is `Alice removed the room name`

#### Scenario: Multi-line topic
- **WHEN** Alice sends an `m.room.topic` with topic `Line one\nLine two`
- **THEN** the state message is `Alice set the room topic to Line one Line two`, and the room topic keeps its newline

#### Scenario: Multi-line name
- **WHEN** Alice sends an `m.room.name` with name `Dev\nTeam`
- **THEN** the state message is `Alice set the room name to Dev Team`

#### Scenario: Topic removed
- **WHEN** Alice sends an `m.room.topic` with an empty `topic`
- **THEN** the state message is `Alice removed the room topic`

#### Scenario: Blank topic
- **WHEN** Alice sends an `m.room.topic` with topic `\n`, and later one with topic `Hello\n`
- **THEN** the state messages are `Alice removed the room topic` and then `Alice set the room topic to Hello`

#### Scenario: Avatar changed and removed
- **WHEN** Alice sends an `m.room.avatar` with url `mxc://s/a`, and later one without `url`
- **THEN** the state messages are `Alice changed the room avatar` and then `Alice removed the room avatar`

#### Scenario: Room upgraded
- **WHEN** Alice sends an `m.room.tombstone` with replacement room `!new:s`
- **THEN** the state message is `Alice upgraded the room`, and the tombstone lines still show the body and `!new:s`

#### Scenario: Room state text in history
- **WHEN** the room is named `New` and a history page `chunk` delivers an older `m.room.name` with name `Old` from Alice
- **THEN** the state message `Alice set the room name to Old` is in the timeline, and the room name is still `New`

#### Scenario: Untracked room keeps no room state text
- **WHEN** an untracked room receives an `m.room.topic` in a sync timeline
- **THEN** the topic is updated, and the room's stored messages and last message are unchanged

### Requirement: State blocks add no timeline messages
State events from a state block — `state.events` of `/sync`, `state` of `GET /rooms/<r>/messages`, and the response of `GET /rooms/<r>/state` — SHALL update the room as their rules say but MUST NOT add any state message (name, topic, avatar, tombstone, alias or membership text). Such an event MUST NOT be recorded as seen, so it still adds its message if it later arrives in a timeline or history `chunk`.

#### Scenario: Old join in a limited sync's state block
- **WHEN** a tracked room gets a limited sync whose `state.events` holds `@bob:s`'s `join` from ts 100 and whose timeline holds a message from `@bob:s`
- **THEN** `@bob:s` is a member and the timeline has no `Membership: … joined the room` message

#### Scenario: Room name in the state block
- **WHEN** a tracked room gets a sync whose `state.events` holds an `m.room.name` with name `Dev`
- **THEN** the room name is `Dev` and no state message is added

#### Scenario: State block event later in history
- **WHEN** an `m.room.canonical_alias` `$a` arrived in a sync's `state.events`, and a later history page `chunk` delivers `$a`
- **THEN** the state message `<sender> set the room aliases to …` is in the timeline

#### Scenario: State of a history page
- **WHEN** a history page has an `m.room.member` `join` for `@carol:s` in its `state` and not in its `chunk`
- **THEN** no `Membership:` message for `@carol:s` is added

### Requirement: Redacted room state text
An `m.room.name`, `m.room.topic` or `m.room.avatar` event that arrived redacted (`unsigned.redacted_because`) SHALL show the redacted message text instead of its room state text: `[Redacted]`, with ` by <redactor>` and `: <reason>` as for messages. A later redaction of such an event SHALL replace its state message with that text.

#### Scenario: Topic event arrived redacted
- **WHEN** an `m.room.topic` from Alice arrives with empty content and `unsigned.redacted_because` from Bob with reason `spam`
- **THEN** the state message is `[Redacted by Bob: spam]`, not `Alice removed the room topic`

#### Scenario: Topic event redacted live
- **WHEN** the timeline has `Alice set the room topic to Hi` for `$t`, and Alice then redacts `$t`
- **THEN** the state message of `$t` becomes `[Redacted]`

### Requirement: State block events and their dependants
A history page's `state` SHALL be applied before its `chunk`, so the chunk's state messages use the display names from the page's member events. A redaction of an event seen only in a state block SHALL be dropped rather than kept pending. Pending events released by a state-block event SHALL be handled as timeline events.

#### Scenario: State of a history page names the chunk's senders
- **WHEN** a history page's `state` holds the `join` of `@erin:s` with displayname `Erin`, and its `chunk` holds her `m.room.name` with name `X`
- **THEN** the state message is `Erin set the room name to X`

#### Scenario: Redaction of a state block event
- **WHEN** an `m.room.name` `$n` arrived only in a state block, and a redaction of `$n` then arrives
- **THEN** the redaction is not kept pending, and `$n` still adds its state message if a later history `chunk` delivers it

#### Scenario: Pending event released by a state block event
- **WHEN** a redaction of `$n` is pending, and `$n` then arrives in a state block
- **THEN** the redaction is handled as a timeline event and recorded as seen

### Requirement: Reply quotes follow edits and redactions
A reply's quote SHALL show the replied message's current version, and SHALL record the edit it shows the same way on every path that fills it. Every reply quoting a message SHALL show a received edit or redaction of it, whether or not it is loaded in the room. An edit SHALL change a quote only under the rules for a message (Edit application, Edit validation): same sender, newer than the applied edit, never on a redacted quote. A redacted quote SHALL show the redaction text and no attachment.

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

#### Scenario: Quote filled from an edited room message keeps its edit state
- **WHEN** `$reply` quotes `$orig` from `@bob:s`, and the room's `$orig` shows the edit `$e` with ts 20
- **THEN** the quote shows the content of `$e`, keeps the id `$orig`, and records the edit `$e` with ts 20 for `$orig`, as a live edit `$e` with ts 20 applied to the quote would

#### Scenario: Quote filled from a room message whose edit is redacted records no edit
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing its only edit `$e`, and a redaction of `$e` arrives while the room holds `$orig`
- **THEN** the quote shows the original content of `$orig` and records no edit

#### Scenario: Older edit after the room drops the message does not change the quote
- **WHEN** the quote of `$orig` was filled from the room's `$orig` showing the edit `$e` with ts 20, the room no longer holds `$orig`, and an edit of `$orig` from `@bob:s` with ts 15 arrives
- **THEN** the quote still shows the content of `$e`, and a later edit with ts 30 changes it

#### Scenario: Fetched event with a bundled edit records that edit
- **WHEN** `$orig` from `@bob:s` with ts 5 and content `question` is known only through the fetched quote, and the fetched event bundles the valid edit `$e` from `@bob:s` with ts 20 and content `new`
- **THEN** the quote shows `new`, keeps the id `$orig` and the timestamp 5, and records the edit `$e` with ts 20 for `$orig`; a later edit of `$orig` with ts 15 does not change it, one with ts 30 does, and a redaction of `$e` (before any later edit) makes it show `question` again

### Requirement: Reply quotes follow the room's message
When the replied message is added to the room after a reply quoted it, including from paginated history or after the room's buffer is opened again, every reply quoting it SHALL show that message's content, formatted content, attachment and redaction state, as long as the room stores it (see Reply quotes show the loaded replied message). A message that arrives already redacted or with a bundled edit SHALL be shown the same way.

#### Scenario: Reopened room delivers the replied message already redacted
- **WHEN** `$reply` quotes `$orig` with content `question`, the buffer is closed and opened again, and history delivers `$orig` with empty content and `unsigned.redacted_because`
- **THEN** the quote shows the redaction text of `$orig` and is marked `was_redacted`

#### Scenario: History delivers the replied message with a bundled edit
- **WHEN** `$reply` quotes `$orig` with content `question`, the buffer is closed and opened again, and history then delivers `$orig` from `@bob:s` with a bundled `m.replace` `$e` from `@bob:s` whose new body is `new`
- **THEN** the quote shows `new`, and after the buffer is closed again, a redaction of `$e` makes it show `question`

### Requirement: A loaded message fills a pending quote
A quote still waiting for its fetch, or whose fetch failed, SHALL show the replied message once the room stores it, and the next reply to that message SHALL NOT fetch it again while the room stores it. A fetch answered after that SHALL NOT change what the quote shows, and a final fetch failure SHALL NOT remove the quote from the replies waiting for it.

#### Scenario: A quote whose fetch failed is filled when the message loads
- **WHEN** the fetch of `$orig` for the quote in `$reply` failed transiently, and `$orig` from `@bob:s` with content `question` is then added to the room
- **THEN** the quote shows `question` from `@bob:s` and is not a placeholder, and a new reply to `$orig` sends no request for it

#### Scenario: A late fetch does not override the loaded message
- **WHEN** the fetch of `$orig` is still in flight, `$orig` is loaded with the applied edit `new`, and the fetch then answers with content `question`
- **THEN** the quote still shows `new`

#### Scenario: A late final failure keeps the quote of a loaded message
- **WHEN** the fetch of `$orig` is still in flight, `$orig` is loaded, and the fetch then fails with HTTP 404
- **THEN** `$reply` still quotes `$orig` and shows it

### Requirement: Reply quotes show the loaded replied message
While the room stores the replied message, a reply's quote SHALL show that stored message as it currently is: its sender, content, formatted content, attachment, mentions, redaction state and edit state. This SHALL hold on every path that changes the stored message, without a separate update of the quote. Readers of the quote (the timeline, editing a reply) SHALL see the same message.

#### Scenario: Quote shows an edit of a loaded message
- **WHEN** `$orig` from `@bob:s` is loaded, `$reply` quotes it, and `@bob:s` edits `$orig` to `new`
- **THEN** the rendered quote of `$reply` shows `new`

#### Scenario: Quote shows a pending edit released when the message loads
- **WHEN** `$reply` quotes `$orig`, an edit of `$orig` to `new` from its sender arrives before `$orig`, and `$orig` is then added to the room
- **THEN** the rendered quote of `$reply` shows `new`

#### Scenario: Quote shows the loaded message whatever its stored id
- **WHEN** `$orig` is loaded showing its applied edit `$e`, and `$reply` quotes `$orig`
- **THEN** the rendered quote shows the content of `$e`, and going to the replied message from `$reply` lands on `$orig`

#### Scenario: Editing a reply to a loaded message
- **WHEN** the user edits their reply whose replied message `$orig` from `@bob:s` is loaded
- **THEN** the edit treats `$orig` as loaded and keeps `@bob:s` in `m.new_content.m.mentions`

### Requirement: Replies to loaded messages are not fetched
A reply whose replied message is stored in the room when the reply is processed SHALL NOT send `GET /rooms/<r>/event/<id>` for it and SHALL show the stored message's quote at once, without a placeholder.

#### Scenario: Reply to a loaded message
- **WHEN** `$orig` from `@bob:s` with content `question` is loaded and a reply to `$orig` arrives
- **THEN** no request to `/rooms/<r>/event/$orig` is sent and the reply's quote shows `question` from `@bob:s`

### Requirement: Reply quotes keep the version of a message that leaves the room
When the room stops storing a replied message that a reply quote is kept for (its buffer is closed, its buffer is opened again, or an untracked room replaces its kept message with a newer one), the quote SHALL keep the version the message showed at that moment, with the edits it remembered, so that later edits, redactions and reverts apply to it as for a quote of an unloaded message.

#### Scenario: Closing the buffer keeps the loaded message's version
- **WHEN** the newest message `$reply` quotes the loaded `$orig`, which shows its edit `$e2` (`newer`) after `$e` (`new`), and the buffer is closed
- **THEN** the quote of `$reply` shows `newer`, and a redaction of `$e2` then makes it show `new`

#### Scenario: Untracked room replaces its kept replied message
- **WHEN** a quote is kept for `$h`, the untracked room keeps `$h` and receives an edit of it to `hi`, and a newer message `$n` then replaces `$h` as the kept message
- **THEN** the quote of `$h` shows `hi`

### Requirement: Untracked rooms still update reply quotes
In an untracked room, an edit or redaction that is dropped because its target is not kept SHALL still update every reply quote of that target (see Reply quotes follow edits and redactions). Nothing SHALL be added to `pending_events`. The room SHALL be marked as changed only when a quote changed. This refines Untracked rooms keep no pending events.

#### Scenario: Untracked room redacts a quoted message
- **WHEN** `$reply` quotes `$old`, the buffer is closed, and a redaction of `$old` arrives
- **THEN** the quote shows the redaction text and is marked `was_redacted`, `pending_events` stays empty, and the room is marked as changed

#### Scenario: Untracked room redacts the applied edit of a quoted message
- **WHEN** the buffer is closed, the room keeps `$old` from `@bob:s` as its last message with the applied edit `$edit` (body `new`), `$reply` quotes `$old` and shows `new`, and a redaction of `$edit` arrives
- **THEN** `$old` shows its original content, the quote of `$old` in `$reply` shows that original content too, `pending_events` stays empty, and the room is marked as changed

#### Scenario: Untracked room edits a quoted message
- **WHEN** `$reply` quotes `$old` from `@bob:s`, the buffer is closed, and `@bob:s` edits `$old` to `new`
- **THEN** the quote shows `new` and `pending_events` stays empty

### Requirement: Untracked rooms keep only their kept message's reply quote
When a room stops being tracked, its cached reply quotes SHALL be dropped, except the quote its kept last message replies to, which SHALL still follow edits, redactions and its pending fetch. That quote's waiting replies SHALL be trimmed to the kept message, or emptied when it is not waiting. Cached quotes of other rooms MUST be kept.

#### Scenario: Closing a buffer drops the room's reply quotes
- **WHEN** tracked room `!r:s` has cached reply quotes for `$a` and `$b`, its newest message `$n` is not a reply, tracked room `!o:s` has one for `$c`, and the buffer of `!r:s` is closed
- **THEN** the reply cache has no entry for `!r:s`, and the entry for `$c` of `!o:s` is unchanged

#### Scenario: Closing a buffer keeps the kept message's quote
- **WHEN** tracked room `!r:s` has cached reply quotes for `$a` and `$b`, its newest message `$rb` replies to `$b`, and the buffer is closed
- **THEN** the reply cache has no entry for `$a` of `!r:s`, and the entry for `$b` is kept and is still the `replying_to` of `$rb`

#### Scenario: The kept quote waits only for the kept message
- **WHEN** the fetch of `$b` is in flight, `$r1`, `$r2` and the newest message `$rb` reply to `$b`, and the buffer is closed
- **THEN** the entry for `$b` lists only `$rb` as waiting, and when the fetch then fails with HTTP 404 `$rb` shows no reply and the entry is dropped

#### Scenario: The kept quote follows a redaction after closing
- **WHEN** the newest message `$reply` quotes the fetched `$orig`, an older reply quotes `$a`, the buffer is closed, and `$orig` is edited and then redacted
- **THEN** the entry for `$a` is dropped, and the quote of `$reply` shows the edit and then the redaction

#### Scenario: Reopening the room fetches the reply again
- **WHEN** a tracked room cached a quote of `$orig`, its newest message is not a reply, its buffer is closed and reopened, and history delivers a reply to `$orig`
- **THEN** the reply gets a new placeholder and `GET /rooms/<r>/event/$orig` is sent again

### Requirement: Late reply fetches leave newer cache entries alone
A reply fetch started before the room stopped being tracked MUST NOT change, drop or retry a cache entry created for the same event after the room was tracked again. When its own entry was dropped, it SHALL fill its own placeholder on success and touch no cache entry; it still marks the room as changed.

#### Scenario: Late fetch after the buffer was closed
- **WHEN** the fetch of `$orig` is still in flight, a newer message that is not a reply arrives, the buffer is closed, and the fetch then succeeds
- **THEN** no error is signaled and the reply cache still has no entry for `$orig`

#### Scenario: Late fetch fills the kept message's quote
- **WHEN** the fetch of `$orig` for the reply `$reply` is still in flight, the buffer is closed while `$reply` is the room's newest message, and the fetch then succeeds
- **THEN** the quote of `$reply` shows the fetched `$orig`

#### Scenario: Late fetch does not touch the entry of the reopened room
- **WHEN** the fetch of `$orig` is still in flight, a newer message that is not a reply arrives, the buffer is closed and reopened, a new reply to `$orig` creates a new placeholder and fetch, and the first fetch then fails with HTTP 404, fails transiently, or succeeds
- **THEN** the new cache entry for `$orig` is kept with its waiting replies, is not marked as failed, and its placeholder is unchanged

### Requirement: mxc URI recognition
A string SHALL count as an mxc URI only when it is exactly `mxc://<server>/<media-id>` where `<server>` is a Matrix server name (DNS name or IPv4 address not made of dots alone, or `[IPv6]`, with an optional port) and `<media-id>` is one or more ASCII letters, digits, `_` or `-`. Every mxc check SHALL use this rule; anything else SHALL be treated as not mxc.

#### Scenario: Valid mxc URI
- **WHEN** a URL is `mxc://s/abc`
- **THEN** it counts as an mxc URI and its download URL is `<hs>/_matrix/client/v1/media/download/s/abc`

#### Scenario: Malformed mxc URIs are rejected
- **WHEN** a URL is `mxc://s/`, `mxc://s/?x`, `mxc://s/#a`, `mxc://s/abc?x`, `mxc://s/a/b`, `mxc:///abc`, `https://s/abc` or a non-string
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Whitespace and control characters are rejected
- **WHEN** a URL contains a newline, carriage return or space in its server or media id, e.g. `mxc://s/a\nHost: evil` or `mxc://s/a b`
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Non-ASCII and percent signs are rejected
- **WHEN** a URL is `mxc://s/é`, `mxc://é.example/abc` or `mxc://s/a%2Fb`
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Dot segments are rejected
- **WHEN** a URL is `mxc://../..`, `mxc://./x`, `mxc://../x` or `mxc://s/..`
- **THEN** it does not count as an mxc URI and has no download URL

#### Scenario: Thumbnail with a malformed mxc URL
- **WHEN** an `m.video` message has a valid `url` and `info.thumbnail_info`, and `info.thumbnail_url` is `mxc://s/?x`
- **THEN** the attachment has no thumbnail, rather than a thumbnail with no url

#### Scenario: Attachment with a malformed mxc URL
- **WHEN** an `m.image` message has `url` `mxc://s/#a`
- **THEN** it has no attachment

### Requirement: mxc download URL
Given a homeserver, every string that counts as an mxc URI SHALL map to `<hs>/_matrix/client/v1/media/download/<server>/<media-id>`, with `<server>` and `<media-id>` percent-encoded. Without a homeserver argument or a client, the conversion SHALL return no URL rather than signal an error.

#### Scenario: Server with a port or an IPv6 literal
- **WHEN** a URL is `mxc://s.example:8448/abc` or `mxc://[::1]:8448/abc`
- **THEN** it counts as an mxc URI and its download URL is `<hs>/_matrix/client/v1/media/download/s.example%3A8448/abc` or `<hs>/_matrix/client/v1/media/download/%5B%3A%3A1%5D%3A8448/abc`

#### Scenario: No homeserver and no client
- **WHEN** `mxc://s/abc` is converted without a homeserver argument and there is no client
- **THEN** no download URL is returned and no error is signalled

### Requirement: Attachment thumbnails
A video or location attachment SHALL carry a thumbnail whenever `info.thumbnail_file` is usable (see Encrypted file object) or `info.thumbnail_url` is an mxc URI; when `info` is not an object there is none. `info.thumbnail_info` is optional: its `w` and `h` give the width and height when they are positive integers, and its string `mimetype` the mimetype. Any other value leaves them unknown and SHALL NOT cause an error.

#### Scenario: Video thumbnail without thumbnail_info
- **WHEN** an `m.video` message with url `mxc://s/v` has `info.thumbnail_url` `mxc://s/t` and no `info.thumbnail_info`
- **THEN** its attachment has a thumbnail with url `<hs>/_matrix/client/v1/media/download/s/t`, and no width, height or mimetype

#### Scenario: Location thumbnail without thumbnail_info
- **WHEN** an `m.location` message with `geo_uri` `geo:1,2` has `info.thumbnail_url` `mxc://s/t` and no `info.thumbnail_info`
- **THEN** its attachment has a thumbnail with mxc url `mxc://s/t`

#### Scenario: Thumbnail size from thumbnail_info
- **WHEN** an `m.video` message has `info.thumbnail_url` `mxc://s/t` and `info.thumbnail_info` `{"w": 1, "h": 2, "mimetype": "image/jpeg"}`
- **THEN** its thumbnail has width 1, height 2 and mimetype `image/jpeg`

#### Scenario: Malformed thumbnail_info
- **WHEN** an `m.video` message has `info.thumbnail_url` `mxc://s/t` and `info.thumbnail_info` is `"x"`, or is an object with `w` `"1"` and `h` `null`
- **THEN** it has a thumbnail with no width or height, and processing the event signals no error

#### Scenario: Thumbnail size that is not a positive integer
- **WHEN** an `m.video` message has `info.thumbnail_url` `mxc://s/t` and `info.thumbnail_info` with `w` and `h` both `0`, both `-5` or both `1.5`
- **THEN** it has a thumbnail with no width or height

#### Scenario: info that is not an object
- **WHEN** an `m.location` message has `info` `"x"`, `5` or `true`
- **THEN** its attachment has no thumbnail, and processing the event signals no error

#### Scenario: No thumbnail without an mxc thumbnail_url
- **WHEN** an `m.video` message has `info.thumbnail_info` but `info.thumbnail_url` is absent or not an mxc URI
- **THEN** its attachment has no thumbnail

#### Scenario: Encrypted thumbnail
- **WHEN** an `m.video` message has a usable `info.thumbnail_file` with the url `mxc://s/t` and `info.thumbnail_info` `{"w": 1, "h": 2}`
- **THEN** its thumbnail has the mxc url `mxc://s/t`, width 1 and height 2, and is marked as encrypted

#### Scenario: Encrypted thumbnail of a location
- **WHEN** an `m.location` message with `geo_uri` `geo:1,2` has a usable `info.thumbnail_file`
- **THEN** its location attachment has the encrypted thumbnail

### Requirement: A failing event is skipped in its batch
When a batch of events is applied to a room (sync, paginated history, or a state refresh), an event that raises an error SHALL be skipped and the rest of the batch SHALL still apply, including events waiting on later events. Outside a sync, a skipped event SHALL be shown as a `warn` message naming the room.

#### Scenario: Bad event in paginated history
- **WHEN** a history page has a valid message `A`, an event that raises an error, and a valid message `B`
- **THEN** `A` and `B` are added to the room's timeline and one `warn` message is shown for the skipped event

### Requirement: Malformed batch entries
Entries of a batch that are not JSON objects, or whose `origin_server_ts` is not a number, MUST NOT break the timestamp ordering of the batch; non-object entries SHALL be skipped. An entry that decodes to nil (an empty object `{}` or `null`) SHALL be dropped without a report; any other non-object entry SHALL be reported as skipped.

#### Scenario: Non-numeric timestamp
- **WHEN** a batch has a valid message with `origin_server_ts` `"x"` and a valid message with `origin_server_ts` `100`
- **THEN** both messages are applied

#### Scenario: Non-object entry
- **WHEN** a batch has the string `"oops"` and a valid message
- **THEN** the valid message is applied and the string is skipped

#### Scenario: Empty object entry
- **WHEN** a batch has `{}` and a valid message
- **THEN** the valid message is applied and no skip is reported

#### Scenario: Non-object entry in a state refresh
- **WHEN** a state refresh returns the string `"oops"` and a valid `m.room.topic` event
- **THEN** the topic is updated and one `warn` message is shown for the skipped entry

### Requirement: Attachment info validation
An image, sticker, file, audio or video attachment SHALL read `content.info` only when it is an object. Its `w` and `h` SHALL be used only when they are positive integers, `size` and `duration` only when they are non-negative integers, and `mimetype` only when it is a string. Any other value, including an `info` that is not an object, SHALL leave that detail unknown. The attachment SHALL still be created from its mxc `url`, and none of these cases SHALL cause an error.

#### Scenario: Well-formed info
- **WHEN** an `m.image` with url `mxc://s/i` has `info` `{"mimetype": "image/png", "w": 10, "h": 20, "size": 300}`
- **THEN** its attachment has mimetype `image/png`, width 10, height 20 and size 300

#### Scenario: Sticker keeps its size
- **WHEN** an `m.sticker` event with url `mxc://s/st` has `info.size` `42`
- **THEN** its image attachment has size 42

#### Scenario: info that is not an object
- **WHEN** an `m.image`, `m.file`, `m.audio` or `m.video` message with an mxc `url` has `info` `"x"`, `5`, `true`, `false` or `["a"]`
- **THEN** it has an attachment with that url and no mimetype, width, height, size or duration, and processing the event signals no error

#### Scenario: Sticker with info that is not an object
- **WHEN** an `m.sticker` event with url `mxc://s/st` has `info` `"x"`
- **THEN** it has an image attachment with mxc url `mxc://s/st`, and processing the event signals no error

#### Scenario: Image size that is not a positive integer
- **WHEN** an `m.image` with an mxc `url` has `info.w` and `info.h` both `"10"`, both `null`, both `false`, both `0`, both `-5` or both `1.5`
- **THEN** its attachment has no width or height, and processing the event signals no error

#### Scenario: Malformed size and duration
- **WHEN** an `m.audio` or `m.video` message with an mxc `url` has `info.size` and `info.duration` both `"1"`, both `-1`, both `1.5` or both `false`, or an `m.file` or `m.image` message has `info.size` set to one of those values
- **THEN** its attachment has no size or duration

#### Scenario: Zero size and duration are kept
- **WHEN** an `m.audio` message with an mxc `url` has `info.size` `0` and `info.duration` `0`
- **THEN** its attachment has size 0 and duration 0

#### Scenario: Non-string mimetype
- **WHEN** an `m.file` message with an mxc `url` has `info.mimetype` `3` or `false`
- **THEN** its attachment has no mimetype

#### Scenario: Malformed info does not stop a sync batch
- **WHEN** one sync response contains an `m.image` whose `info` is `"x"` and, after it, a well-formed text message in the same room
- **THEN** both messages are added to the room timeline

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

### Requirement: Non-string display names in membership text
When the membership text of an `m.room.member` event is chosen and built, a `displayname` or `unsigned.prev_content.displayname` that is not a string SHALL count as absent, exactly as if the field were missing. Processing such an event SHALL NOT cause an error.

#### Scenario: Display name changed to a non-string
- **WHEN** `@bob:s` has display name `Bob` in room `!r:s`, no global profile name is known, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and `displayname` `5`
- **THEN** the text is `Membership: @bob:s removed their display name`, the display name of `@bob:s` in `!r:s` is `@bob:s`, and no error is signaled

#### Scenario: Display name changed from a non-string
- **WHEN** a `join` for `@t:s` has prev `join` with displayname `5` and new displayname `T`
- **THEN** the text is `Membership: T changed display name to T`

#### Scenario: Non-string display name on both sides
- **WHEN** a `join` for `@t:s` has prev `join` with displayname `5`, new displayname `true`, and the same avatar_url
- **THEN** no membership message is added, and no error is signaled

### Requirement: Space children
An `m.space.child` event SHALL add its `state_key` to the space's `space_rooms` when its content has a non-empty `via` array. Otherwise SHALL remove it: empty content, a missing or empty `via`, or a `via` that is not an array. Events from paginated history change nothing (see History pages keep current state).

#### Scenario: Space child added
- **WHEN** a sync delivers `m.space.child` for `!child:s` with content `{"via":["s"]}` in space `!sp:s`
- **THEN** `!child:s` is in the `space_rooms` of `!sp:s`

#### Scenario: Space child removed
- **WHEN** `!child:s` is in the `space_rooms` of `!sp:s` and a sync delivers `m.space.child` for `!child:s` with content `{}`
- **THEN** `!child:s` is no longer in the `space_rooms` of `!sp:s`, and the room list no longer shows it under `!sp:s`

#### Scenario: Space child without via
- **WHEN** `!child:s` is in the `space_rooms` of `!sp:s` and a sync delivers `m.space.child` for `!child:s` with content `{"suggested":true}`
- **THEN** `!child:s` is no longer in the `space_rooms` of `!sp:s`

#### Scenario: Removal in history ignored
- **WHEN** `!child:s` is in the `space_rooms` of `!sp:s` and a history page delivers `m.space.child` for `!child:s` with content `{}`
- **THEN** `!child:s` is still in the `space_rooms` of `!sp:s`

### Requirement: Room type
An `m.room.create` event with state key `""` SHALL set the room type to the `type` string of its content, or to none when `type` is missing or not a string. Events from paginated history change nothing.

#### Scenario: Create event sets the room type
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"10","type":"m.space"}`
- **THEN** the room type is `m.space`

#### Scenario: Room type from history ignored
- **WHEN** a history page delivers `m.room.create` with content `{"type":"m.space"}` for a room with no type
- **THEN** the room still has no type

### Requirement: Non-string event text fields count as absent
A message's `body`, an attachment's `filename`, an `m.room.topic` `topic`, an `m.room.avatar` `url` and an `m.room.tombstone` `body` SHALL be used only when they are strings. Any other value (number, boolean, object, array) SHALL be treated as absent: no message content, no file name, the topic `""`, no avatar URL, the default tombstone body `This room has been upgraded`. Handling the event, rendering the room, the room list or room info, and saving the session SHALL signal no error.

#### Scenario: Fetched reply with a non-string body
- **WHEN** a reply's quoted event is fetched from the server and its content has `body` `5`, `{"a": 1}` or `["x"]`
- **THEN** the reply quote is filled with no content, and rendering the room signals no error

#### Scenario: Attachment with a non-string filename
- **WHEN** an `m.file` message with url `mxc://s/f` has `filename` `5`, `true` or `["a.txt"]`
- **THEN** it has an attachment with mxc url `mxc://s/f` and no file name, and rendering the room and the room list signals no error

#### Scenario: Non-string topic
- **WHEN** a joined room with topic `Old` receives an `m.room.topic` whose `topic` is `5`, `{"a": 1}` or `["x"]`
- **THEN** the room topic is `""`, the state message is `<sender> removed the room topic`, and rendering the room and room info signals no error

#### Scenario: Non-string avatar url
- **WHEN** a joined room with avatar url `mxc://s/a` receives an `m.room.avatar` whose `url` is `5` or `{"a": 1}`
- **THEN** the room has no avatar url, the state message is `<sender> removed the room avatar`, and rendering room info and saving the session signal no error

#### Scenario: Non-string tombstone body
- **WHEN** a joined room receives an `m.room.tombstone` whose `body` is `5` and that has no `replacement_room`
- **THEN** the stored tombstone body is `This room has been upgraded`, and rendering the room signals no error

### Requirement: Sticker messages are marked
A message built from an `m.sticker` event SHALL be marked as a sticker; a message built from an `m.room.message` event SHALL NOT, whatever its msgtype. The mark SHALL stay when an edit changes the message's content or attachment, or when the edit is reverted, and it SHALL be kept in the stored room cache. A message read from a cache that has no mark SHALL count as not a sticker.

#### Scenario: Sticker event
- **WHEN** an `m.sticker` event with url `mxc://s/st` arrives
- **THEN** its message is marked as a sticker and has an image attachment

#### Scenario: Image message is not a sticker
- **WHEN** an `m.room.message` of msgtype `m.image` with url `mxc://s/i` arrives
- **THEN** its message is not marked as a sticker

#### Scenario: Edit keeps the sticker mark
- **WHEN** sticker `$st` is followed by an `m.room.message` edit of `$st` from the same sender
- **THEN** `$st` is still marked as a sticker

#### Scenario: Cache round trip
- **WHEN** a room whose last message is a sticker is saved to the cache and loaded again
- **THEN** the loaded message is marked as a sticker

#### Scenario: Cache written before the mark existed
- **WHEN** a cached message has no sticker field
- **THEN** it loads as not a sticker

### Requirement: Reverting to an edit shows that edit's attachment
When a message or a reply quote that knows its version before the first edit reverts to a remaining edit because the edit it showed was redacted, its attachment SHALL be that remaining edit's attachment, else the earlier version's, or none. The redacted edit's attachment MUST NOT stay. A message that does not know that version keeps its attachment. Non-revert edits are unchanged.

#### Scenario: Revert to a text edit drops the redacted edit's attachment
- **WHEN** text message `$h` with content `hello` is edited by `$e1` (ts 10, `m.text` `v1`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/b`), and then `$e2` is redacted
- **THEN** `$h` shows `v1` and has no attachment

#### Scenario: Revert to a text edit restores the original attachment
- **WHEN** image message `$i` with url `mxc://s/a` is edited by `$e1` (ts 10, `m.text` `v1`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/b`), and then `$e2` is redacted
- **THEN** `$i` shows `v1` and its attachment's url is `mxc://s/a`

#### Scenario: Revert to an edit that has its own attachment
- **WHEN** image message `$i` with url `mxc://s/a` is edited by `$e1` (ts 10, `m.image` with url `mxc://s/b`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/c`), and then `$e2` is redacted
- **THEN** `$i`'s attachment's url is `mxc://s/b`

#### Scenario: Untracked room reverts the attachment too
- **WHEN** an untracked room keeps text message `$h`, which is edited by `$e1` (ts 10, `m.text` `v1`) and then by `$e2` (ts 20, `m.image` with url `mxc://s/b`), and then `$e2` is redacted
- **THEN** `$h` shows `v1` and has no attachment

#### Scenario: Quote of an unloaded message reverts the attachment
- **WHEN** the quote of an unloaded text message `$orig` received the edits `$e1` (ts 10, `m.text` `v1`) and `$e2` (ts 20, `m.image` with url `mxc://s/b`), and `$e2` is redacted
- **THEN** the quote shows `v1`, has no attachment, and keeps the id `$orig`

#### Scenario: Message without its version before the first edit keeps its attachment
- **WHEN** a message restored from the cache shows edit `$e2` (with url `mxc://s/b`) but does not know its version before the first edit, and `$e2` is redacted while edit `$e1` (`m.text` `v1`) remains
- **THEN** the message shows `v1` and its attachment's url stays `mxc://s/b`

### Requirement: Message msgtype
A message SHALL record the msgtype of the version it shows: the string `msgtype` of `m.new_content` for a valid edit, else of the content, and none when it is not a string. An applied edit SHALL set it from its `m.new_content`, a reverted edit SHALL restore the version shown before, a redacted message SHALL record none, and the stored room cache SHALL keep it. A cached message without one SHALL load with none.

#### Scenario: Emote message
- **WHEN** an `m.room.message` of msgtype `m.emote` with body `waves` arrives
- **THEN** its message records msgtype `m.emote`

#### Scenario: Non-string msgtype
- **WHEN** an `m.room.message` with body `hi` and `msgtype` `5` arrives
- **THEN** its message is shown and records no msgtype

#### Scenario: Edit changes the msgtype
- **WHEN** notice `$n` is followed by a same-sender edit of `$n` whose `m.new_content` has msgtype `m.text`
- **THEN** `$n` records msgtype `m.text`

#### Scenario: Fetched event with a bundled replacement
- **WHEN** an `m.text` event is built with a valid bundled replacement whose `m.new_content` has msgtype `m.notice`
- **THEN** its message records msgtype `m.notice`

#### Scenario: Reverting an edit restores the msgtype
- **WHEN** emote `$e` is edited by `$x` with an `m.new_content` of msgtype `m.text`, and `$x` is then redacted
- **THEN** `$e` records msgtype `m.emote` again

#### Scenario: Reverting to a remaining edit restores its msgtype
- **WHEN** emote `$e` is edited by `$x1` with an `m.new_content` of msgtype `m.emote`, then by `$x2` with msgtype `m.text`, and `$x2` is then redacted, in a tracked or an untracked room
- **THEN** `$e` records msgtype `m.emote`

#### Scenario: Edit with a non-string msgtype
- **WHEN** emote `$e` is followed by a same-sender edit whose `m.new_content` has `msgtype` `5`
- **THEN** `$e` records no msgtype

#### Scenario: Redaction clears the msgtype
- **WHEN** emote `$e` is redacted
- **THEN** `$e` records no msgtype

#### Scenario: Cache round trip
- **WHEN** a room whose last message is a notice is saved to the cache and loaded again
- **THEN** the loaded message records msgtype `m.notice`

#### Scenario: Cache written before the msgtype was saved
- **WHEN** a cached message has no msgtype field
- **THEN** it loads with no msgtype

### Requirement: Member read receipts
`m.receipt` SHALL keep, for each room, the latest receipt of every user (the current user included) per thread: `main` for a missing `thread_id` or `"main"`, else the `thread_id`. Both `m.read` and `m.read.private` SHALL count; other receipt types SHALL be ignored. Each receipt SHALL hold its event id, its `ts`, and the event's timestamp when known. Receipts SHALL be merged into the ones kept, never replace the whole set.

#### Scenario: Merge
- **WHEN** a room keeps receipts for `@bob:s` and `@carol:s` and a sync carries only a receipt for `@bob:s`
- **THEN** `@carol:s`'s receipt is still kept and `@bob:s`'s is updated

#### Scenario: Thread receipt kept apart
- **WHEN** `@bob:s` has a main receipt on `$a` and a receipt with `thread_id` `$root` on `$r1` arrives
- **THEN** `@bob:s` has a main receipt on `$a` and a `$root` receipt on `$r1`

#### Scenario: Private receipt accepted
- **WHEN** the current user's `m.read.private` receipt with `thread_id` `$root` arrives
- **THEN** the current user's `$root` receipt is kept

#### Scenario: Receipt on an event not loaded
- **WHEN** `@bob:s`'s receipt points at an event the room has not loaded
- **THEN** the receipt is kept with no event timestamp

### Requirement: Member receipts move forward only
A member receipt SHALL replace the kept receipt of the same user and thread only when its `ts` is greater, or when either has no `ts`. An older or equal `ts` SHALL be ignored. Within one `m.receipt` event, the receipt with the greatest `ts` for a user and thread SHALL win.

#### Scenario: Newer receipt
- **WHEN** `@bob:s`'s main receipt has ts 1000 and one with ts 2000 on a later event arrives
- **THEN** `@bob:s`'s main receipt moves to the later event

#### Scenario: Older receipt ignored
- **WHEN** `@bob:s`'s main receipt has ts 2000 and one with ts 1000 arrives
- **THEN** `@bob:s`'s main receipt does not change

### Requirement: Custom reaction shortcodes
When an `m.reaction` is added under a key that counts as an mxc URI, the client SHALL record its shortcode for that key on the target message. The shortcode is the content's `shortcode`, or else `com.beeper.reaction.shortcode`, trimmed. A value that is not a string, is empty, or holds a control character SHALL be ignored. The first shortcode recorded for a key SHALL be kept. Removing a key's last reaction SHALL drop its shortcode.

#### Scenario: Shortcode recorded
- **WHEN** a reaction with key `mxc://s/a` and content `shortcode` `:party:` is added to `$m`
- **THEN** `$m` records the shortcode `:party:` for `mxc://s/a`

#### Scenario: Prefixed field used as fallback
- **WHEN** a reaction with key `mxc://s/a` has no `shortcode` and has `com.beeper.reaction.shortcode` `party`
- **THEN** the recorded shortcode for `mxc://s/a` is `party`

#### Scenario: First shortcode wins
- **WHEN** `mxc://s/a` already has the shortcode `:party:` on `$m` and another reaction with key `mxc://s/a` and shortcode `:fiesta:` is added
- **THEN** the shortcode stays `:party:` and both reactions are listed under `mxc://s/a`

#### Scenario: Later reaction fills a missing shortcode
- **WHEN** the first reaction with key `mxc://s/a` had no shortcode and a later one has shortcode `:party:`
- **THEN** the recorded shortcode for `mxc://s/a` is `:party:`

#### Scenario: Invalid shortcode ignored
- **WHEN** a reaction with key `mxc://s/a` has `shortcode` `"a\nb"`, `"  "` or `42`
- **THEN** no shortcode is recorded for `mxc://s/a` and the reaction is still added

#### Scenario: Non-mxc keys record no shortcode
- **WHEN** a reaction with key `👍` has `shortcode` `:thumbsup:`
- **THEN** no shortcode is recorded for `👍`

#### Scenario: Shortcode dropped with the last reaction
- **WHEN** `$m` has the only reaction `$r` with key `mxc://s/a` and shortcode `:party:`, and `$r` is redacted
- **THEN** `$m` has neither a `mxc://s/a` reaction key nor a shortcode for it

### Requirement: Join rules state
The client SHALL keep a joined room's join rules from its latest `m.room.join_rules` event with state key `""`, from sync state blocks and timelines: the `join_rule` string, and the `room_id` strings of the `allow` entries whose `type` is `m.room_membership`. Events from paginated history, other state keys, and a missing or non-string `join_rule` SHALL change nothing. The event adds no timeline message.

#### Scenario: Join rule from sync
- **WHEN** a sync delivers `m.room.join_rules` with content `{"join_rule":"invite"}` for a joined room
- **THEN** the room's join rule is `invite` with no allowed spaces

#### Scenario: Restricted join rule
- **WHEN** a sync delivers `m.room.join_rules` with `{"join_rule":"restricted","allow":[{"type":"m.room_membership","room_id":"!space:s"},{"type":"org.example.other"}]}`
- **THEN** the room's join rule is `restricted` and its allowed spaces are `!space:s` only

#### Scenario: History does not replace the join rule
- **WHEN** a room's join rule is `public` and a history page delivers an older `m.room.join_rules` with `{"join_rule":"invite"}`
- **THEN** the room's join rule is still `public`

#### Scenario: Join rule without a string
- **WHEN** a room's join rule is `invite` and a sync delivers `m.room.join_rules` with `{"join_rule":5}`
- **THEN** the room's join rule is still `invite`

### Requirement: Room version
An `m.room.create` event with state key `""` SHALL set the room version to the `room_version` string of its content, or to `1` when `room_version` is missing, as the Matrix specification defines. Events from paginated history change nothing.

#### Scenario: Create event sets the room version
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"10"}`
- **THEN** the room version is `10`

#### Scenario: Create event without a version
- **WHEN** a sync delivers `m.room.create` with content `{"creator":"@a:s"}`
- **THEN** the room version is `1`

#### Scenario: Room version from history ignored
- **WHEN** a room has version `10` and a history page delivers `m.room.create` with `{"room_version":"6"}`
- **THEN** the room version is still `10`

### Requirement: Room history visibility
Each joined room SHALL keep its history visibility: unknown until seen, else the `history_visibility` string of the room's `m.room.history_visibility` event with state key `""`. A missing, empty or non-string value SHALL count as `shared`, the Matrix default. Events from sync timelines and state blocks and from a state refresh SHALL set it; events from paginated history SHALL NOT. The event SHALL add no timeline message.

#### Scenario: Visibility from a sync
- **WHEN** a sync delivers an `m.room.history_visibility` with `history_visibility` `joined` for `!r:s`
- **THEN** the history visibility of `!r:s` is `joined`

#### Scenario: Visibility in a history page
- **WHEN** the room's history visibility is `joined` and a history page `chunk` delivers an older `m.room.history_visibility` with `shared`
- **THEN** the history visibility is still `joined`

#### Scenario: Missing value
- **WHEN** a sync delivers an `m.room.history_visibility` with empty content
- **THEN** the history visibility is `shared`

#### Scenario: Value unknown to the client
- **WHEN** a sync delivers an `m.room.history_visibility` with `history_visibility` `org.example.custom`
- **THEN** the history visibility is `org.example.custom`

#### Scenario: Unknown until seen
- **WHEN** a room was joined and no `m.room.history_visibility` event was seen
- **THEN** its history visibility is unknown

### Requirement: Published addresses state
The client SHALL keep a joined room's published addresses apart: the main address (`alias`, or none) and the alternative addresses (`alt_aliases`), each trimmed, blank entries ignored. They SHALL be unknown until an `m.room.canonical_alias` event is seen or fetched. Sync state blocks, timelines and the room-list state refresh set them; history pages SHALL NOT.

#### Scenario: Main and alternative addresses
- **WHEN** a sync delivers `m.room.canonical_alias` with `{"alias":"#dev:s","alt_aliases":["#d:s"]}`
- **THEN** the room's main address is `#dev:s` and its alternative addresses are `#d:s`

#### Scenario: Alternatives without a main address
- **WHEN** a sync delivers `m.room.canonical_alias` with `{"alt_aliases":["#d:s"]}`
- **THEN** the room has no main address and its alternative addresses are `#d:s`

#### Scenario: History page
- **WHEN** a history page holds an older `m.room.canonical_alias` event
- **THEN** the room's published addresses are unchanged

### Requirement: Room guest access
Each joined room SHALL keep its guest access: unknown until seen, else the `guest_access` string of the room's `m.room.guest_access` event with state key `""`. A missing, empty or non-string value SHALL count as `forbidden`, the Matrix default. Events from sync timelines and state blocks and from a state refresh SHALL set it; events from paginated history SHALL NOT. The event SHALL add no timeline message.

#### Scenario: Guest access from a sync
- **WHEN** a sync delivers an `m.room.guest_access` with `guest_access` `can_join` for `!r:s`
- **THEN** the guest access of `!r:s` is `can_join` and no timeline message is added

#### Scenario: Guest access in a history page
- **WHEN** the room's guest access is `can_join` and a history page `chunk` delivers an older `m.room.guest_access` with `forbidden`
- **THEN** the guest access is still `can_join`

#### Scenario: Missing guest access value
- **WHEN** a sync delivers an `m.room.guest_access` with empty content
- **THEN** the guest access is `forbidden`

#### Scenario: Guest access value unknown to the client
- **WHEN** a sync delivers an `m.room.guest_access` with `guest_access` `org.example.custom`
- **THEN** the guest access is `org.example.custom`

#### Scenario: Guest access unknown until seen
- **WHEN** a room was joined and no `m.room.guest_access` event was seen
- **THEN** its guest access is unknown

### Requirement: Tombstone replacement room must be a string
An `m.room.tombstone` `replacement_room` SHALL be used only when it is a non-empty string; any other value SHALL count as no replacement room.

#### Scenario: Non-string replacement room
- **WHEN** an `m.room.tombstone` has `replacement_room` `5`
- **THEN** the tombstone has no replacement room, and rendering the room signals no error

### Requirement: Room predecessor
An `m.room.create` event with state key `""` SHALL set the room's predecessor from `predecessor` in its content: the `room_id` string, the `event_id` string when there is one, and the create event's sender. When `predecessor` is missing, is not an object, or has no non-empty `room_id` string, the room has no predecessor. A fetched create event SHALL set it the same way. Events from paginated history change nothing.

#### Scenario: Create event with a predecessor
- **WHEN** a sync delivers `m.room.create` from `@admin:s` with content `{"room_version":"10","predecessor":{"room_id":"!old:s","event_id":"$tomb"}}`
- **THEN** the room's predecessor is room `!old:s`, event `$tomb`, sender `@admin:s`

#### Scenario: Predecessor without event id
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"12","predecessor":{"room_id":"!old"}}`
- **THEN** the room's predecessor is room `!old` with no event id

#### Scenario: No predecessor
- **WHEN** a sync delivers `m.room.create` with content `{"room_version":"10"}`
- **THEN** the room has no predecessor

#### Scenario: Malformed predecessor
- **WHEN** a sync delivers `m.room.create` with content `{"predecessor":"!old:s"}`
- **THEN** the room has no predecessor and no error is signalled

#### Scenario: Predecessor from history ignored
- **WHEN** a history page delivers `m.room.create` with a `predecessor` for a room with no predecessor
- **THEN** the room still has no predecessor

#### Scenario: Fetched create event
- **GIVEN** a room whose creators are unknown is opened
- **WHEN** the fetched `m.room.create` has a `predecessor` with `room_id` `!old:s`
- **THEN** the room's predecessor is `!old:s` and its room buffers re-render

### Requirement: Pinned events state
An `m.room.pinned_events` event with state key `""` from a sync state block, a sync timeline or a fetched state SHALL set the room's pinned events to its `pinned` list: strings only, in order, repeats dropped. A missing or non-list `pinned` SHALL count as empty. An event from paginated history SHALL leave the stored list unchanged.

#### Scenario: Initial sync
- **WHEN** an initial sync's state block holds `m.room.pinned_events` with `pinned` `["$a", "$b"]`
- **THEN** the room's pinned events are `$a`, `$b` and no timeline message is added

#### Scenario: Invalid entries
- **WHEN** `pinned` is `["$a", 3, "$a", "$b"]`
- **THEN** the room's pinned events are `$a`, `$b`

#### Scenario: Not a list
- **WHEN** `pinned` is a string
- **THEN** the room has no pinned events

#### Scenario: History page
- **WHEN** a history page holds an older `m.room.pinned_events` with `pinned` `["$x"]`
- **THEN** the room's pinned events stay as they were

#### Scenario: Other state key
- **WHEN** an `m.room.pinned_events` has state key `"x"`
- **THEN** the room's pinned events stay as they were

### Requirement: Pinned events timeline text
A timeline (live or history) `m.room.pinned_events` event SHALL add a state message comparing the old and new lists. The old list is `unsigned.prev_content.pinned` when `prev_content` is present; otherwise the stored list for a live event, and empty for a history event. One id added and none removed reads `X pinned a message`; one removed and none added `X unpinned a message`; anything else `X changed the pinned messages`.

#### Scenario: Pin
- **WHEN** Bob sends `pinned` `["$a", "$b"]` with `prev_content.pinned` `["$a"]`
- **THEN** the timeline shows `Bob pinned a message`, referring to `$b`

#### Scenario: Unpin
- **WHEN** Bob sends `pinned` `["$a"]` with `prev_content.pinned` `["$a", "$b"]`
- **THEN** the timeline shows `Bob unpinned a message`, referring to `$b`

#### Scenario: Several changes
- **WHEN** Bob sends `pinned` `["$c"]` with `prev_content.pinned` `["$a", "$b"]`
- **THEN** the timeline shows `Bob changed the pinned messages`, referring to no message

#### Scenario: Live event without previous content
- **WHEN** the room's stored list is `$a` and a live event with `pinned` `[]` and no `prev_content` arrives
- **THEN** the timeline shows `Bob unpinned a message`, referring to `$a`

#### Scenario: First pin in history
- **WHEN** a history event with `pinned` `["$a"]` and no `prev_content` is loaded
- **THEN** the timeline shows `Bob pinned a message`

### Requirement: Own event replaces its local echo
When a message event from the user, from sync, history or a single fetch, has the transaction id of a local echo of its room in `unsigned.transaction_id`, or the event id the server returned for it, the client SHALL remove that echo when it adds the message. When the server returns the id of an event that was already handled, the client SHALL remove the echo then.

#### Scenario: Sync before the answer
- **WHEN** the event arrives with the echo's `transaction_id` and the request is answered later
- **THEN** the message is shown exactly once after the event and after the answer

#### Scenario: Answer before sync
- **WHEN** the request is answered with `$1` and the event `$1` arrives later
- **THEN** the message is shown exactly once at every moment

#### Scenario: Server without transaction ids
- **WHEN** the event `$1` arrives without a `transaction_id` and the request is then answered with `$1`
- **THEN** the message is shown exactly once after the answer

#### Scenario: Room opened again
- **WHEN** a confirmed message has not come back through sync, and the user closes and opens the room, whose history holds its event
- **THEN** the message is shown exactly once

#### Scenario: Another user's transaction id
- **WHEN** an event from another user has the `transaction_id` of an echo
- **THEN** the echo stays

### Requirement: Sent message missing from a limited sync
A `limited` sync timeline may leave out the event of a message sent just before. When a limited timeline of a room was processed while a local echo was waiting and its event did not arrive, the client SHALL fetch that event from `GET /rooms/<r>/event/<id>` once its id is known, and handle it as a timeline event. When the fetch fails, the echo SHALL stay.

#### Scenario: Two quick messages in one sync
- **WHEN** `one` and `two` were confirmed as `$1` and `$2`, and a limited sync brings only `$2`
- **THEN** `$1` is fetched, and the timeline shows `one` and `two` once each, in the server's order

#### Scenario: Limited sync before the answer
- **WHEN** a limited sync without the event of `one` arrives while `one` is still being sent, and the request is then answered with `$1`
- **THEN** `$1` is fetched

#### Scenario: Limited sync after a failure
- **WHEN** the send of `one` fails although the server received it, a limited sync leaves out its event, and the user sends `one` again and gets `$1`
- **THEN** `$1` is fetched

#### Scenario: Event in the limited sync
- **WHEN** a limited sync holds the event of the only waiting echo
- **THEN** nothing is fetched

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

### Requirement: Room encryption state
A joined room's encryption SHALL be unknown, encrypted or unencrypted. An `m.room.encryption` event with an empty state key, from a state block, the live timeline or a history page, SHALL make the room encrypted, whatever its content, since encryption cannot be turned off. A room SHALL become unencrypted only when the client fetches its `m.room.encryption` state and gets 404.

#### Scenario: Encryption in the state block
- **WHEN** the sync state block of `!r:s` contains an `m.room.encryption` event with state key `""`
- **THEN** `!r:s` is encrypted

#### Scenario: Encryption from history
- **WHEN** a history page of an unencrypted-or-unknown room contains an `m.room.encryption` event with state key `""`
- **THEN** the room is encrypted

#### Scenario: Encryption turned on later
- **GIVEN** the room `!r:s` is unencrypted
- **WHEN** a live `m.room.encryption` event arrives for it
- **THEN** `!r:s` is encrypted

#### Scenario: Non-empty state key ignored
- **WHEN** an `m.room.encryption` event with state key `x` arrives
- **THEN** the room's encryption is unchanged

#### Scenario: Fetched state not found
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** the client fetches `/rooms/!r:s/state/m.room.encryption/` and gets `404 M_NOT_FOUND`
- **THEN** `!r:s` is unencrypted

#### Scenario: Fetched state found
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** the client fetches `/rooms/!r:s/state/m.room.encryption/` and gets 200
- **THEN** `!r:s` is encrypted

#### Scenario: Late fetch does not downgrade
- **GIVEN** the client started fetching the encryption of `!r:s`
- **WHEN** a sync makes `!r:s` encrypted and the fetch then answers 404
- **THEN** `!r:s` stays encrypted

### Requirement: Room encryption from a state refresh
A room-list state refresh SHALL apply `m.room.encryption` events like the other refreshed state types. When a successful refresh returns an `m.room.create` event and no `m.room.encryption` event, both with an empty state key, the room SHALL become unencrypted, unless it is already encrypted. Without `m.room.create` the state is not complete, and an unknown encryption SHALL stay unknown.

#### Scenario: Refresh without encryption
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** a state refresh of `!r:s` succeeds and returns an `m.room.create` event but no `m.room.encryption` event
- **THEN** `!r:s` is unencrypted

#### Scenario: Refresh with an incomplete state
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** a state refresh of `!r:s` answers 200 with an empty list
- **THEN** the encryption of `!r:s` stays unknown

#### Scenario: Refresh with encryption
- **WHEN** a state refresh of `!r:s` returns an `m.room.encryption` event with state key `""`
- **THEN** `!r:s` is encrypted and the refresh reports `State updated` if it was not encrypted before

#### Scenario: Refresh never downgrades
- **GIVEN** `!r:s` is encrypted
- **WHEN** a state refresh returns no `m.room.encryption` event
- **THEN** `!r:s` stays encrypted

### Requirement: Call invite timeline text
An `m.call.invite` event from a timeline or a history page `chunk` SHALL add the state message `<sender> started a video call` when `content.offer.sdp` is a string that contains a line starting with `m=video`, and `<sender> started a voice call` otherwise. `<sender>` is the sender's display name in the room.

#### Scenario: Voice call
- **WHEN** Alice sends an `m.call.invite` with `call_id` `c1` and an SDP offer with only an `m=audio` line
- **THEN** the timeline has the state message `Alice started a voice call`

#### Scenario: Video call
- **WHEN** Alice sends an `m.call.invite` with `call_id` `c1` and an SDP offer with `m=audio` and `m=video` lines
- **THEN** the timeline has the state message `Alice started a video call`

#### Scenario: Invite without an offer
- **WHEN** Alice sends an `m.call.invite` with `call_id` `c1` and no `offer`
- **THEN** the timeline has the state message `Alice started a voice call`

### Requirement: Call answer and signalling events add no text
An `m.call.answer` SHALL add no timeline message. It SHALL only record its `origin_server_ts` as the answer time of its call. `m.call.candidates`, `m.call.select_answer`, `m.call.negotiate` and `m.call.sdp_stream_metadata_changed` SHALL add no message, change no room state and not mark the room as changed.

#### Scenario: Answer
- **WHEN** Bob sends an `m.call.answer` for `call_id` `c1`
- **THEN** no message is added to the timeline

#### Scenario: Candidates
- **WHEN** Alice sends an `m.call.candidates` for `call_id` `c1`
- **THEN** no message is added and the room is not marked as changed

### Requirement: Call hangup timeline text
An `m.call.hangup` SHALL add one state message, chosen in this order:
- `Missed call from <caller>` when `reason` is `invite_timeout`, or when the caller hung up and no answer was recorded
- `Call ended, <duration>` when an answer was recorded
- `<sender> ended the call` in any other case, including when the invite was not seen

`<caller>` is the display name of the invite's sender, or of the hangup's sender when the invite was not seen.

#### Scenario: Answered call ends
- **WHEN** Alice invites to `c1` at ts 0, Bob answers at ts 10000, and Alice hangs up at ts 190000
- **THEN** the hangup adds `Call ended, 3 min`

#### Scenario: Missed call by timeout
- **WHEN** Alice invites to `c1` and later sends a hangup for `c1` with `reason` `invite_timeout`
- **THEN** the hangup adds `Missed call from Alice`

#### Scenario: Caller cancels before an answer
- **WHEN** Alice invites to `c1` and hangs up `c1` with `reason` `user_hangup` before any answer
- **THEN** the hangup adds `Missed call from Alice`

#### Scenario: Timeout without a known invite
- **WHEN** a hangup for an unknown `c9` arrives from Alice with `reason` `invite_timeout`
- **THEN** the hangup adds `Missed call from Alice`

#### Scenario: Hangup without a known invite
- **WHEN** a hangup for an unknown `c9` arrives from Bob with `reason` `user_hangup`
- **THEN** the hangup adds `Bob ended the call`

#### Scenario: Callee hangs up without answering
- **WHEN** Alice invites to `c1` and Bob sends a hangup for `c1` with `reason` `user_busy` and no answer was recorded
- **THEN** the hangup adds `Bob ended the call`

### Requirement: Call duration format
The duration of `Call ended, <duration>` SHALL be the time from the recorded answer to the hangup, both by `origin_server_ts`. Under 60 seconds it SHALL be `<n> sec`, with whole seconds rounded down and never negative. From 60 seconds on it SHALL be `<n> min`, rounded to the nearest minute, with half a minute rounding up.

#### Scenario: Short call
- **WHEN** a call is answered at ts 1000 and hung up at ts 43500
- **THEN** the hangup adds `Call ended, 42 sec`

#### Scenario: Rounded minutes
- **WHEN** a call is answered at ts 0 and hung up at ts 150000
- **THEN** the hangup adds `Call ended, 3 min`

#### Scenario: Long call
- **WHEN** a call is answered at ts 0 and hung up 75 minutes later
- **THEN** the hangup adds `Call ended, 75 min`

### Requirement: Call reject timeline text
An `m.call.reject` SHALL add the state message `<sender> declined the call`.

#### Scenario: Reject
- **WHEN** Bob sends an `m.call.reject` for `call_id` `c1`
- **THEN** the timeline has the state message `Bob declined the call`

### Requirement: Per-room call table
A tracked room SHALL remember, for each `call_id` from an invite or answer it handled, the caller, the invite time and the answer time, in memory only. Events from history pages SHALL fill it too. The entry SHALL be dropped after its hangup or reject is handled, and the whole table SHALL be cleared when the room stops being tracked. It is never saved.

#### Scenario: Table cleared on untrack
- **WHEN** a tracked room handled an invite for `c1`, the room is untracked, and a hangup for `c1` from Bob then arrives
- **THEN** the hangup is treated as one with no known invite

#### Scenario: Invite and hangup in one history page
- **WHEN** a history page `chunk` holds an invite for `c1` from Alice and a hangup for `c1` from Alice with `reason` `invite_timeout`
- **THEN** both `Alice started a voice call` and `Missed call from Alice` are in the timeline

### Requirement: Call events follow state message rules
Call timeline messages SHALL be state messages. They SHALL never be desktop notification candidates. An untracked room SHALL keep none, and its last message SHALL stay as it was. A call event whose `call_id` is missing or not a non-empty string SHALL add no message, unless it arrived redacted.

#### Scenario: No desktop notification
- **WHEN** a sync delivers Alice's `m.call.invite` in a room that is not shown
- **THEN** the call message is not a notification candidate

#### Scenario: Missing call id
- **WHEN** Alice sends an `m.call.hangup` without `call_id`
- **THEN** no message is added

#### Scenario: Untracked room
- **WHEN** an untracked room receives an `m.call.invite`
- **THEN** its stored messages and last message are unchanged

### Requirement: Redacted call events
An `m.call.invite`, `m.call.hangup` or `m.call.reject` that arrived redacted SHALL show the redacted message text (`[Redacted]`, with ` by <redactor>` and `: <reason>`) in place of its call text, even though its `call_id` is gone. A later redaction of a call event whose message is loaded SHALL replace that message with the same text.

#### Scenario: Invite arrived redacted
- **WHEN** an `m.call.invite` from Alice arrives with empty content and `unsigned.redacted_because` from Alice
- **THEN** the state message is `[Redacted]`

#### Scenario: Invite redacted live
- **WHEN** the timeline has `Alice started a voice call` for `$i`, and Alice then redacts `$i`
- **THEN** the state message of `$i` becomes `[Redacted]`

### Requirement: Call member state
`org.matrix.msc3401.call.member` and `m.rtc.member` state events SHALL update the room's call members, keyed by state key, with an expiry time in ms. They come from a sync timeline, a sync state block or the room state response. They SHALL add no timeline message. They SHALL mark the room as changed only when the set of active members changes.

#### Scenario: Member joins
- **WHEN** a sync delivers an `org.matrix.msc3401.call.member` with state key `_@alice:s_DEV` and a session content
- **THEN** the room has an active call and no timeline message is added

#### Scenario: Member in the state block
- **WHEN** a sync's `state.events` holds an `m.rtc.member` with a session content
- **THEN** the room has an active call

#### Scenario: Member found by the room state refresh
- **WHEN** the user presses `u` on a room in the rooms list and the room state holds an `org.matrix.msc3401.call.member` with a session content
- **THEN** the room has an active call and `State updated for <room>` is shown

#### Scenario: Refresh of the same member
- **WHEN** a member with an active session sends a new session event for the same state key
- **THEN** the room still has an active call and the call set is reported unchanged

### Requirement: Call member content formats
A content with a `memberships` array SHALL be the legacy format. It counts as active until the latest expiry among its memberships. Each membership expiry is `expires_ts`, or `created_ts` (else the event's `origin_server_ts`) plus `expires`. Any other non-empty object content SHALL be a session. Its expiry is `created_ts` (else `origin_server_ts`) plus `expires`, or plus 4 hours when `expires` is not a number. A session whose `application` is a string other than `m.call` SHALL not count.

#### Scenario: Session with expires
- **WHEN** a session event has `origin_server_ts` 1000 and `expires` 60000, and the time is 30000
- **THEN** the room has an active call

#### Scenario: Default session expiry
- **WHEN** a session event without `expires` has `origin_server_ts` 0, and the time is 3 hours later
- **THEN** the room has an active call

#### Scenario: Legacy membership with future expiry
- **WHEN** a legacy event has `memberships` with one entry whose `expires_ts` is in the future
- **THEN** the room has an active call

#### Scenario: Other application
- **WHEN** a session event has `application` `m.other`
- **THEN** it does not make the room's call active

### Requirement: Leaving and expiry of call members
An empty content (`{}`, also from a redaction), an empty `memberships` array, or a content whose expiry has passed SHALL remove the state key from the call members. A room SHALL have an active call while at least one stored member has not expired, judged at the time of the check.

#### Scenario: Member leaves
- **WHEN** the only call member sends an event with content `{}`
- **THEN** the room has no active call and the room is marked as changed

#### Scenario: Expired session
- **WHEN** the only call member's session expired one minute ago
- **THEN** the room has no active call

#### Scenario: Empty legacy memberships
- **WHEN** the only call member sends a legacy event with an empty `memberships` array
- **THEN** the room has no active call

### Requirement: History pages keep call members
Call member events from a paginated history page, in its `chunk` or its `state`, SHALL NOT change the room's call members.

#### Scenario: Old call member in history
- **WHEN** a room has no call members and a history page delivers an older session event
- **THEN** the room still has no active call

### Requirement: Poll start messages
An `m.poll.start` or `org.matrix.msc3381.poll.start` event that parses as a poll (see Poll start parsing) SHALL add a timeline message whose content is the question text, with no formatted content, plus its poll data. It is otherwise a normal message: activity, unread counts, notification candidates, threads and replies follow the message rules.

#### Scenario: Stable poll start
- **WHEN** a tracked room receives `m.poll.start` `$p` whose `m.poll` has question `Lunch?` and answers `a` "Pizza" and `b` "Sushi"
- **THEN** `$p` is a message with content `Lunch?`, its poll has those two answers in that order, and the room's last activity is `$p`

#### Scenario: Poll question in the room preview and notification
- **WHEN** a live `m.poll.start` from another user with question `Lunch?` arrives in a room that notifies for every message
- **THEN** the room's last message reads `Lunch?` and the desktop notification body is `Lunch?`

#### Scenario: Poll inside a thread
- **WHEN** `m.poll.start` `$p` has `m.relates_to` `{rel_type: m.thread, event_id: $root}` and `$root` is loaded
- **THEN** `$p` has thread root `$root` and `$root`'s replies count goes up by one

### Requirement: Poll start parsing
The poll SHALL be read from `content["m.poll"]` or `content["org.matrix.msc3381.poll.start"]`. Texts SHALL be read from an `m.text` list (first entry with no `mimetype` or `text/plain` and a string `body`) or from an `org.matrix.msc1767.text` string. Answer ids are `m.id` or `id`. The question SHALL be a non-blank string, and at least one answer SHALL remain (see Poll answers and options).

#### Scenario: Unstable poll start
- **WHEN** `org.matrix.msc3381.poll.start` has `org.matrix.msc3381.poll.start` `{question: {org.matrix.msc1767.text: "Lunch?"}, kind: "org.matrix.msc3381.poll.undisclosed", max_selections: 2, answers: [{id: "a", org.matrix.msc1767.text: "Pizza"}, {id: "b", org.matrix.msc1767.text: "Sushi"}]}`
- **THEN** the message content is `Lunch?`, the poll is undisclosed, allows 2 selections and has answers `a` "Pizza" and `b` "Sushi"

#### Scenario: HTML-only text entry skipped
- **WHEN** the question's `m.text` is `[{mimetype: "text/html", body: "<b>Q</b>"}, {body: "Q"}]`
- **THEN** the question is `Q`

### Requirement: Poll answers and options
Answers without a string id or a non-blank text SHALL be dropped, a repeated id SHALL keep its first answer, and only the first 20 answers SHALL be kept. `max_selections` SHALL default to 1 when missing or not an integer and SHALL be limited to 1..number of answers. The kind is disclosed for `m.disclosed` or `org.matrix.msc3381.poll.disclosed`, and undisclosed otherwise.

#### Scenario: Defaults
- **WHEN** a poll start has no `kind` and no `max_selections`
- **THEN** the poll is undisclosed and allows 1 selection

#### Scenario: Selections limited to the answer count
- **WHEN** a poll with 3 valid answers has `max_selections` 10
- **THEN** the poll allows 3 selections

#### Scenario: Invalid answers dropped
- **WHEN** a poll's answers are `[{m.id: "a", m.text: [{body: "A"}]}, {m.text: [{body: "No id"}]}, {m.id: "a", m.text: [{body: "Again"}]}, {m.id: "c", m.text: [{body: " "}]}]`
- **THEN** the poll has only the answer `a` "A"

### Requirement: Malformed poll start falls back to text
A poll start that does not parse as a poll SHALL add a plain message with the text fallback: the top-level `m.text` (as in Poll start parsing), else `org.matrix.msc1767.text`, else a string `body`. A start with neither poll nor fallback SHALL add nothing. A poll start that arrives redacted SHALL show the redaction text as any redacted message does.

#### Scenario: No answers
- **WHEN** a poll start's poll has a question but no valid answers, and `m.text` `[{body: "Lunch? 1. Pizza"}]`
- **THEN** a plain message `Lunch? 1. Pizza` with no poll data is added

#### Scenario: Nothing usable
- **WHEN** a poll start has no parsable poll and no text fallback
- **THEN** no message is added and the room is not marked as changed

#### Scenario: Arrived redacted
- **WHEN** a poll start arrives with `unsigned.redacted_because` from its author and empty content
- **THEN** it shows `[Redacted]` and has no poll data

### Requirement: Poll edits are ignored
Polls SHALL NOT be edited. A poll start with an `m.replace` relation SHALL add nothing, an edit (of any event type) that targets a message with poll data SHALL change nothing, and an `m.replace` bundled in a poll start's `unsigned.m.relations` SHALL be ignored.

#### Scenario: Edit targeting a poll
- **WHEN** the poll `$p` is loaded and its sender sends an `m.room.message` edit of `$p` with new body `Dinner?`
- **THEN** `$p` still reads its question and keeps its poll data, and the room is not marked as changed

#### Scenario: Poll start that replaces another
- **WHEN** an `m.poll.start` with `m.relates_to` `{rel_type: m.replace, event_id: $p}` arrives
- **THEN** no message is added and `$p` is unchanged

### Requirement: Poll responses are recorded
An `m.poll.response` or `org.matrix.msc3381.poll.response` with an `m.reference` relation to a loaded poll SHALL be recorded on it with its event id, sender, timestamp and selections (`m.selections`, else `org.matrix.msc3381.poll.response.answers`; not a list means invalid). It adds no message. An event id already recorded SHALL NOT be recorded again and the room SHALL NOT be marked as changed.

#### Scenario: Response recorded
- **WHEN** `@bob:s` sends `m.poll.response` `$r` with `m.selections` `["a"]` referencing the loaded poll `$p`
- **THEN** `$p`'s poll records `$r` from `@bob:s`, no message is added, and the room's last activity is unchanged

#### Scenario: Unstable response
- **WHEN** `org.matrix.msc3381.poll.response` has `org.matrix.msc3381.poll.response` `{answers: ["b"]}` referencing `$p`
- **THEN** it is recorded with selections `["b"]`

#### Scenario: Re-delivered response
- **WHEN** `$r` was recorded on `$p` and is delivered again by a later sync or a relations page
- **THEN** `$p` lists `$r` once and the room is not marked as changed

#### Scenario: Response to a message that is not a poll
- **WHEN** a response references the loaded plain message `$m`
- **THEN** nothing is recorded and the room is not marked as changed

### Requirement: Poll ends are recorded
An `m.poll.end` or `org.matrix.msc3381.poll.end` with an `m.reference` relation to a loaded poll SHALL be recorded on it with its event id, sender and timestamp, whoever sent it. It adds no message. Whether it counts is decided by the tally (see Poll end validity). A recorded event id SHALL NOT be recorded again.

#### Scenario: End recorded
- **WHEN** the poll's sender sends `m.poll.end` `$e` referencing `$p`
- **THEN** `$p`'s poll records `$e` and no message is added

### Requirement: Poll relations with unknown targets
A poll response or end whose poll is not loaded SHALL become pending in a tracked room and be dropped in an untracked room, as reactions are (see Untracked rooms keep no pending events). A relation without a valid target id SHALL be ignored.

#### Scenario: Response before its poll
- **WHEN** a tracked room receives response `$r` to `$p` and `$p` arrives later in a history page
- **THEN** `$r` is recorded on `$p` once `$p` is handled

#### Scenario: Untracked room
- **WHEN** an untracked room whose kept message is not `$p` receives a response to `$p`
- **THEN** nothing is kept pending

#### Scenario: Response to the kept message of an untracked room
- **WHEN** an untracked room's kept message is the poll `$p` and a response to `$p` arrives
- **THEN** the response is recorded on `$p`

### Requirement: Poll vote tally
The tally SHALL count, per user, only the counted response with the latest timestamp, a tie going to the greater event id. A response counts when the poll is open or its timestamp is not after the first valid end. Selections SHALL be cut to `max_selections`, then unknown ids and repeats dropped. A vote left empty or invalid is spoiled: that user has no vote.

#### Scenario: Latest response wins
- **WHEN** `@bob:s` responds `["a"]` at ts 10 and `["b"]` at ts 20
- **THEN** `b` has 1 vote, `a` has 0, and there is 1 voter

#### Scenario: Out-of-order delivery
- **WHEN** `@bob:s`'s response `["b"]` at ts 20 is handled before his response `["a"]` at ts 10 from a history page
- **THEN** `b` has 1 vote and `a` has 0

#### Scenario: Selections cut to max_selections
- **WHEN** a poll allowing 1 selection gets `["b", "a"]` from `@bob:s`
- **THEN** only `b` gets his vote

#### Scenario: Unknown ids ignored
- **WHEN** a poll allowing 2 selections gets `["zzz", "a"]`
- **THEN** `a` gets the vote and no other answer does

#### Scenario: Spoiled vote removes the earlier choice
- **WHEN** `@bob:s` responds `["a"]` at ts 10 and `[]` at ts 20
- **THEN** `a` has 0 votes and there are 0 voters

### Requirement: Poll end validity
An end SHALL count only when its sender is the poll's sender or a user whose power level allows redacting the poll's sender's events (as Redact permission rules, applied to that user). Unknown power levels allow it. Of the counting ends, the one with the earliest timestamp closes the poll.

#### Scenario: End from an unauthorised user
- **WHEN** `@eve:s`, level 0 in a room where `redact` is 50, ends `@bob:s`'s poll
- **THEN** the poll stays open

#### Scenario: End from a moderator
- **WHEN** `@mod:s`, level 50 in that room, ends `@bob:s`'s poll
- **THEN** the poll is closed

#### Scenario: Second end
- **WHEN** the poll's sender ends the poll at ts 30 and again at ts 50, and `@bob:s` responds at ts 40
- **THEN** the poll closed at ts 30 and `@bob:s`'s response at ts 40 does not count

#### Scenario: Response at the end's timestamp
- **WHEN** a valid end has ts 30 and a response has ts 30
- **THEN** the response counts

### Requirement: Poll results visibility
The tally SHALL give per-answer counts, the number of voters, the user's own counted selection, whether the poll is closed and, for a closed poll with votes, its winning answers (those with the highest count). Counts of an undisclosed poll SHALL be hidden until it is closed; the user's own selection and the voter count are always known.

#### Scenario: Undisclosed poll before its end
- **WHEN** an undisclosed poll has 3 voters and is open
- **THEN** the tally has 3 voters and the user's own selection but no per-answer counts

#### Scenario: Winners
- **WHEN** a closed poll has `a` 2 votes, `b` 2 votes and `c` 1 vote
- **THEN** the winners are `a` and `b`

### Requirement: Redacting poll events
Redacting a poll start SHALL redact its message as for any message and drop its poll data. Redacting a recorded response or end SHALL remove it from its poll, so the user's previous kept response counts again if there is one. In an untracked room, a response or end on the kept message SHALL be removed as reactions are.

#### Scenario: Redact the poll
- **WHEN** the poll `$p` with responses is redacted by its author
- **THEN** `$p` shows `[Redacted]` and has no poll data

#### Scenario: Redact the latest response
- **WHEN** `@bob:s` responded `["a"]` at ts 10 and `["b"]` at ts 20, and the ts 20 response is redacted
- **THEN** `a` has 1 vote and `b` has 0

#### Scenario: Redact the end
- **WHEN** the only valid end of `$p` is redacted
- **THEN** `$p` is open again

### Requirement: Loading poll relations
A poll SHALL be completed with all its `m.reference` relations from the relations endpoint, following `next_batch` for at most 20 pages, when first shown in a tracked room buffer. Only poll responses and ends from the pages, encrypted ones included, SHALL be handled, as history. The load state is not cached. A response that arrives after the room was untracked or its messages cleared SHALL change nothing.

#### Scenario: Paginated relations
- **WHEN** the poll `$p` is first rendered and the relations endpoint returns two pages of responses joined by `next_batch`
- **THEN** both pages are requested, every response is recorded on `$p` once, and the poll is marked loaded

#### Scenario: Other relations skipped
- **WHEN** a relations page holds an `m.room.message` with an `m.reference` relation to `$p`
- **THEN** no message is added for it

#### Scenario: Page cap
- **WHEN** the 20th page still has a `next_batch`
- **THEN** no more pages are requested and the poll is marked incomplete

#### Scenario: Load failure
- **WHEN** the relations request fails
- **THEN** the responses already recorded are kept and the poll is marked failed

#### Scenario: Room untracked meanwhile
- **WHEN** the room buffer is closed before the relations response arrives
- **THEN** the response changes nothing and requests no further page

#### Scenario: Encrypted votes
- **WHEN** a relations page holds an encrypted vote whose key the helper has
- **THEN** the vote is counted

#### Scenario: Encrypted event that is no vote
- **WHEN** a relations page holds an encrypted event that is decrypted to a message
- **THEN** no message is added for it

### Requirement: Poll votes survive a dropped window
When a detached window holding a poll is dropped, the poll's responses and ends SHALL be handled as its reactions are: those of the window SHALL go with the poll, and those from outside the window SHALL be kept pending on the poll. When the poll is loaded again, its tally SHALL count them again.

#### Scenario: Window shown again
- **WHEN** a window holds the poll `$p`, a live vote `$r` for `$p` arrives, the user returns to the live timeline and then jumps to `$p` again
- **THEN** `$p` counts `$r` again once its relations are loaded

### Requirement: Poll answer text on one line
Each run of whitespace in an answer text, newlines included, SHALL become one space, and the text SHALL be trimmed, so an answer fits on its line.

#### Scenario: Answer text on one line
- **WHEN** an answer's text is `"Pizza\n\nwith   cheese"`
- **THEN** the answer text is `Pizza with cheese`

### Requirement: Local poll records
A response or end recorded locally (see `message-actions` Local vote record, and Ending a poll) SHALL NOT replace the timestamp of a recorded event. The server copy of a locally recorded vote or end SHALL replace the local record, matched by event id or by its `unsigned.transaction_id`, and its timestamp SHALL be the server's from then on.

#### Scenario: Server timestamp kept
- **WHEN** the user's response `$v` arrived by sync with timestamp 5000, and the answer to its send then records it locally
- **THEN** `$v` is listed once with timestamp 5000

#### Scenario: Server copy replaces the local record
- **WHEN** the user's vote is recorded locally and its copy arrives by sync with timestamp 6000
- **THEN** the vote is listed once, with timestamp 6000, as a server record

### Requirement: Relations of a poll of a detached window
When the poll belongs to the detached window of the room, the events its relations load handles for the first time SHALL belong to the window, not to the live timeline, so a window page holding them SHALL NOT make the window join the live timeline.

#### Scenario: Relations of a poll of the window
- **WHEN** the room shows a detached window holding the poll `$p`, the relations load records `$r1`, and a newer page of the window holds `$r1`
- **THEN** the window stays detached

### Requirement: Encrypted messages count as messages
A placeholder (see matrix-encryption "Encrypted message placeholder") SHALL follow the message rules for last activity, unread activity, thread reply counts, notification candidates, ignored users and the last message an unopened room keeps. An encrypted event that adds no placeholder SHALL change none of these.

#### Scenario: Unread room
- **WHEN** Bob's encrypted message arrives in a room that is not open
- **THEN** the room is unread and its last message is the placeholder

#### Scenario: Encrypted reaction
- **WHEN** an encrypted event with the `rel_type` `m.annotation` arrives
- **THEN** the room's last activity and unread state do not change

### Requirement: Encrypted messages ignore plaintext edits
A plaintext `m.replace` event targeting an encrypted message, decrypted or not, SHALL be ignored, whether it arrives live, bundled with the encrypted event, or for a quoted message, and also when a later edit is redacted. A plaintext reaction SHALL be shown on the message.

#### Scenario: Plaintext edit
- **WHEN** an `m.room.message` edit from the same sender targets the encrypted message `$e`
- **THEN** `$e` still shows the placeholder text and is not marked as edited

#### Scenario: Plaintext reaction
- **WHEN** Alice reacts 👍 in the clear to the encrypted message `$e`
- **THEN** the placeholder of `$e` shows the 👍 reaction

#### Scenario: Plaintext edit of a decrypted message
- **WHEN** a plaintext edit from the same sender targets the decrypted message `$e`
- **THEN** `$e` keeps its decrypted text and is not marked as edited

#### Scenario: Redacted edit
- **WHEN** a plaintext edit and an encrypted edit target the decrypted message `$e`, and the encrypted one is redacted
- **THEN** `$e` shows its original text, not that of the plaintext edit

### Requirement: Redacted encrypted messages
Redacting an encrypted message SHALL replace its placeholder or decrypted text with the usual redaction text, live or when the event arrives already redacted. Redacting an encrypted edit, reaction or poll vote SHALL undo it when it was applied, and else change no message.

#### Scenario: Live redaction
- **WHEN** the encrypted message `$e` is redacted
- **THEN** it is shown as a redacted message and no longer as a placeholder

#### Scenario: Redacted before it arrived
- **WHEN** a history page holds an `m.room.encrypted` event with `unsigned.redacted_because`
- **THEN** the redaction text is shown

#### Scenario: Decrypted reaction redacted
- **WHEN** a decrypted reaction shown on `$e` is redacted
- **THEN** `$e` no longer shows it

#### Scenario: Decrypted message redacted
- **WHEN** the decrypted message `$e` is redacted and the user presses `V` on it
- **THEN** neither its text nor its ciphertext is shown

### Requirement: Decryption is no new activity
Decrypting an event SHALL change no last activity, unread activity, unread count, read marker or thread reply count, and SHALL NOT change which messages are missing or where the next page of history starts.

#### Scenario: Old message readable
- **WHEN** the key of a message in a room that was read completely arrives
- **THEN** the message shows its text and the room does not become unread

#### Scenario: Missing messages
- **WHEN** a page of missing messages holds only encrypted events
- **THEN** the next page is requested from the same place as in an unencrypted room, whether or not they can be decrypted

### Requirement: Encrypted file object
A `file` or `thumbnail_file` object SHALL be usable when its `url` is an mxc URI, `v` is `v2`, `key.alg` is `A256CTR`, and `key.k`, `iv` and `hashes.sha256` are base64 of 32, 16 and 32 bytes, with or without padding. When such a field is an object with any field, it SHALL be used instead of the `url` or `thumbnail_url` next to it, and when it is not usable there SHALL be no attachment or thumbnail. Any other value SHALL count as absent. None of these SHALL cause an error.

#### Scenario: Both given
- **WHEN** a message has a usable `file` with the url `mxc://s/enc` and a `url` `mxc://s/plain`
- **THEN** its attachment is the encrypted `mxc://s/enc`

#### Scenario: Unusable file
- **WHEN** an `m.file` message has the `url` `mxc://s/plain` and a `file` whose `v` is `v3`, whose `key` is `"x"`, or that has no `hashes`
- **THEN** it has no attachment, its body is shown as text, and processing the event signals no error

#### Scenario: File that is not an object
- **WHEN** an `m.image` message has the `url` `mxc://s/plain` and the `file` `5`, `"x"` or `[]`
- **THEN** its attachment is the plain `mxc://s/plain`

#### Scenario: In an event that is not encrypted
- **WHEN** an `m.room.message` that was sent in the clear has a usable `file`
- **THEN** it has the same attachment as a decrypted message with that `file`
