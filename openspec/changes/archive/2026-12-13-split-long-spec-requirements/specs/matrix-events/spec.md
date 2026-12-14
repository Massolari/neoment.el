## ADDED Requirements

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
Messages with msgtype `m.image`, `m.file`, `m.audio` or `m.video`, and `m.sticker` events (as image), all with an mxc `content.url`, SHALL carry an attachment. The media download URL SHALL be `<hs>/_matrix/client/v1/media/download/<server>/<id>`. Video and location thumbnails SHALL come from `info.thumbnail_url`/`thumbnail_info`.

#### Scenario: Image attachment
- **WHEN** an `m.image` has url `mxc://s/abc`
- **THEN** the attachment url is `<hs>/_matrix/client/v1/media/download/s/abc` and `mxc_url` is `mxc://s/abc`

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
A member event from outside paginated history SHALL keep the global profile names fresh: for the user's own id it SHALL set the global name (newer wins), and for another user it SHALL forget a cached global name that differs from the event's name, so it is fetched again.

#### Scenario: Own rename from another client
- **WHEN** the user's profile name `Old Me` is cached and a sync delivers a `join` for the user's own id with displayname `New Me`
- **THEN** the user's display name outside a room context (the room-list header) is `New Me`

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

## MODIFIED Requirements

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

### Requirement: Replies to redacted messages
When the asynchronously fetched replied event carries `unsigned.redacted_because`, it SHALL fill the reply as a redacted message (see Message body and formatted content) and SHALL NOT be treated as unavailable, even though its `content` is empty. A bundled `m.replace` on a redacted fetched event SHALL be ignored.

#### Scenario: Reply to a redacted message
- **WHEN** the fetched replied event has empty `content` and `unsigned.redacted_because`
- **THEN** the reply keeps its `replying_to`, whose content is `[Redacted]` or `[Redacted by <name>]` and which is marked `was_redacted`

#### Scenario: Replied event unavailable
- **WHEN** the fetch fails, or returns an event with no `content` and no `unsigned.redacted_because`
- **THEN** the reply has no `replying_to`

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

### Requirement: Edits carry attachments
When an applied `m.replace` edit has an `m.new_content` whose `msgtype` is an attachment type (image, video, audio, file or location) with an mxc `url` (or, for a location, a `geo_uri` of the form `geo:lat,lon` as defined in Location attachments), the target message's attachment SHALL become the one it describes, built as for a normal message of that type. This SHALL hold for live, pending and embedded (`unsigned["m.relations"]["m.replace"]`) edits.

#### Scenario: Notice edited into a video
- **WHEN** an `m.notice` message `$n` from `@alice:s` is edited by `@alice:s` with `m.new_content` of `msgtype` `m.video`, `url` `mxc://s/vid`, `filename` `video.mp4` and `info` `{duration: 12000, w: 480, h: 864, size: 2726771, mimetype: "video/mp4"}`
- **THEN** message `$n` has a video attachment with that url, duration, size and mimetype, and its content is the edit's `body`

#### Scenario: Edit embedded in the original event
- **WHEN** the original event arrives with an `unsigned["m.relations"]["m.replace"]` from the same sender whose `m.new_content` is a video
- **THEN** the message has the video attachment

#### Scenario: Pending edit with an attachment
- **WHEN** an edit with a video `m.new_content` arrives before its target, and the target then arrives from the same sender
- **THEN** the target has the video attachment

### Requirement: Location messages have an attachment
A message with `msgtype` `m.location` and a `geo_uri` of the form `geo:lat,lon` (as defined in Location attachments) SHALL have a location attachment, even though it has no `url`.

#### Scenario: Regular location message
- **WHEN** a message with `msgtype` `m.location` and `geo_uri` `geo:1.5,2.5` arrives
- **THEN** it has a location attachment whose url is `https://maps.google.com/?q=1.5,2.5`

#### Scenario: Message edited into a location
- **WHEN** a text message is edited by its sender with an `m.new_content` of `msgtype` `m.location` and `geo_uri` `geo:1.5,2.5`
- **THEN** the message has the location attachment

## REMOVED Requirements

### Requirement: Message content
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Message body and formatted content", "Edit content replaces the message content", "Edit content of fetched events", "Message mentions", "Edit content attachment", which hold its text and all of its scenarios.

### Requirement: Edits
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Edit application", "Edit mentions", "Pending and embedded edits", "Edits of redacted messages are ignored", which hold its text and all of its scenarios.

### Requirement: Replies
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Reply relation and fetch", "Replacement of a fetched replied event", "Reply mentions", "Reply fetch failures", which hold its text and all of its scenarios.

### Requirement: Attachments
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Message attachments", "Location attachments", which hold its text and all of its scenarios.

### Requirement: Membership events and text
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Membership updates members and room names", "Membership timeline text", "Membership text names and state blocks", which hold its text and all of its scenarios.

### Requirement: Redactions
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Pending and repeated redactions", "Redacting an edit", "Redacting a message", "Redacting a reaction", which hold its text and all of its scenarios.

### Requirement: Redaction text
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Redaction text format", "Redactor name in redaction text", which hold its text and all of its scenarios.

### Requirement: Unread rule
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Unread room rule", "Loaded read marker events", "Read marker events that are not loaded", which hold its text and all of its scenarios.

### Requirement: Display names and effective ids
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Per-room display names", "Display names from joined_members", "Display names from history", "Display name lookup", "Global profile names from member events", "Global profile name fetch", "Effective message id", which hold its text and all of its scenarios.

### Requirement: Paginated history keeps current state
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "History pages keep current state", "History pages still add timeline text", which hold its text and all of its scenarios.

### Requirement: A failing event does not stop its batch
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "A failing event is skipped in its batch", "Malformed batch entries", which hold its text and all of its scenarios.
