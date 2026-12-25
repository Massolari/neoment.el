# room-permissions Specification

## Purpose

Tracks each joined room's power levels and decides whether the user may send a given event type in it, so the client can refuse actions the server would reject.

## Requirements

### Requirement: Power levels state
The client SHALL keep the content of a joined room's latest `m.room.power_levels` state event (state key `""`) from sync state blocks and timelines. A power-levels event in paginated history MUST NOT replace it. A redacted power-levels event SHALL replace them with its remaining content (redaction keeps keys such as `users`, `users_default`, `events` and `events_default`, and drops the others).

#### Scenario: Power levels from sync
- **WHEN** a sync delivers `m.room.power_levels` with `events_default` 50 for a joined room
- **THEN** the room's power levels hold `events_default` 50

#### Scenario: History does not replace current power levels
- **WHEN** a room has power levels with `events_default` 0 and a history page contains an older `m.room.power_levels` with `events_default` 50
- **THEN** the room's power levels still hold `events_default` 0

#### Scenario: Redacted power levels keep their remaining content
- **WHEN** a redacted `m.room.power_levels` event whose remaining content has `events_default` 50 is applied
- **THEN** the room's power levels hold `events_default` 50

#### Scenario: Power-levels change adds no timeline message
- **WHEN** a sync timeline delivers an `m.room.power_levels` event
- **THEN** no timeline message is added for it

### Requirement: Room creators
For a room whose `m.room.create` content has a `room_version` that is an integer string of 12 or more, the client SHALL record the creators: the create event's sender plus the user ids in `additional_creators`. For other room versions it SHALL record no creators. Once a current `m.room.create` (not one from paginated history) has been applied or fetched, the creators SHALL count as known, even when there are none; until then they are unknown.

#### Scenario: Version 12 room
- **WHEN** an `m.room.create` from `@a:s` with `room_version` `"12"` and `additional_creators` `["@b:s"]` is applied
- **THEN** the room's creators are `@a:s` and `@b:s`

#### Scenario: Older room version
- **WHEN** an `m.room.create` from `@a:s` with `room_version` `"10"` is applied
- **THEN** the room has no creators and its creators are known

#### Scenario: Create event in history
- **WHEN** an `m.room.create` from a history page is applied to a room whose creators are unknown
- **THEN** the creators stay unknown

### Requirement: Send permission rule
The client SHALL treat the user as allowed to send event type T in a room exactly when: the power levels are unknown, the user is a creator, or the user's level is at least T's required level. The user's level is `users[<user>]`, else `users_default`, else 0. T's required level is `events[T]`, else `events_default`, else 0. Integers and strings holding an integer (surrounding whitespace aside) count as levels; other values count as absent.

#### Scenario: Below events_default
- **WHEN** the power levels are `{events_default: 50, users: {"@me:s": 0}}` and the user is `@me:s`
- **THEN** the user may not send `m.room.message`

#### Scenario: Event-specific level wins
- **WHEN** the power levels are `{events_default: 50, events: {"m.reaction": 0}}` and the user has no entry in `users`
- **THEN** the user may send `m.reaction` but not `m.room.message`

#### Scenario: Sticker level is separate from messages
- **WHEN** the power levels are `{events_default: 0, events: {"m.sticker": 50}}` and the user has no entry in `users`
- **THEN** the user may send `m.room.message` but not `m.sticker`

#### Scenario: Users default
- **WHEN** the power levels are `{events_default: 10, users_default: 10}` and the user has no entry in `users`
- **THEN** the user may send `m.room.message`

#### Scenario: Unknown power levels
- **WHEN** no power levels are known for the room
- **THEN** the user may send `m.room.message`

#### Scenario: Empty power levels
- **WHEN** the room's power levels content is empty
- **THEN** the user may send `m.room.message`

#### Scenario: String level
- **WHEN** the power levels are `{events_default: "50", users: {"@me:s": "50"}}` and the user is `@me:s`
- **THEN** the user may send `m.room.message`

#### Scenario: String level with whitespace
- **WHEN** the power levels are `{events_default: " 50 ", users: {"@me:s": 0}}` and the user is `@me:s`
- **THEN** the user may not send `m.room.message`

#### Scenario: Creator of a version 12 room
- **WHEN** the user is a recorded creator of the room and the power levels are `{events_default: 100}`
- **THEN** the user may send `m.room.message`

### Requirement: Fetch unknown power levels
When a room is opened (a new buffer or an existing one) and its power levels are unknown, the client SHALL fetch `GET /rooms/<r>/state/m.room.power_levels/` and apply it like the sync event. A `404` SHALL record empty power levels. Other errors leave them unknown, with no error shown. Power levels a sync set while the request was in flight SHALL NOT be replaced. When the data arrives the room's buffers SHALL re-render.

#### Scenario: Restored room without cached power levels
- **WHEN** a room restored from a cache without power levels is opened and the fetch returns `events_default` 50 for a user at level 0
- **THEN** the room's buffer re-renders with the read-only notice

#### Scenario: Reopening an existing buffer
- **WHEN** the buffer of a room whose power levels are unknown already exists and the room is opened again
- **THEN** the power levels are fetched

#### Scenario: Power levels not found
- **WHEN** the power-levels fetch returns `404`
- **THEN** the room's power levels are empty and the user may send `m.room.message`

### Requirement: Fetch unknown creators
When a room is opened and its creators are unknown, the client SHALL fetch `GET /rooms/<r>/state/m.room.create/`, independently of the power levels, and apply it like the sync event, which makes the creators known and sets the room type and the room version. Errors leave them unknown, with no error shown. Creators a sync set while the request was in flight SHALL NOT be replaced. When the creators change the room's buffers SHALL re-render.

#### Scenario: Creators unknown while power levels are known
- **WHEN** a room with power levels known from sync but creators unknown (an older cache) is opened, and the fetched `m.room.create` makes the user a creator of a version 12 room
- **THEN** only the create event is requested and the room's buffer re-renders without the read-only notice

#### Scenario: Known power levels are not fetched
- **WHEN** a room whose power levels and creators are known is opened
- **THEN** no request is sent

#### Scenario: Fetched create event sets the room version
- **WHEN** a room with unknown creators is opened and the fetched `m.room.create` has `room_version` `9`
- **THEN** the room version is `9`

### Requirement: Refreshed room state includes permissions
Refreshing a room's state from the room list SHALL also apply its `m.room.power_levels`, `m.room.create` and `m.room.join_rules` events, through the same handling as sync. When the power levels, creators, room version or join rules change, the room's buffers SHALL re-render.

#### Scenario: Power levels changed by a state refresh
- **WHEN** the user refreshes the state of a room and the fetched state has `m.room.power_levels` with `events_default` 50 for a user at level 0
- **THEN** `State updated for <room>` is shown, the room's power levels hold `events_default` 50 and its buffer re-renders

#### Scenario: Join rule changed by a state refresh
- **WHEN** the room's join rule is `invite` and the user refreshes its state, which has `m.room.join_rules` with `{"join_rule":"public"}`
- **THEN** `State updated for <room>` is shown and the room's join rule is `public`

### Requirement: Moderation levels
The room's power levels SHALL also hold the `invite`, `kick`, `ban` and `redact` levels of the `m.room.power_levels` content. Values that are not power levels (see Send permission rule) count as absent, and absent ones SHALL take the Matrix defaults: `invite` 0, `kick` 50, `ban` 50, `redact` 50. Empty power levels SHALL have these defaults.

#### Scenario: Levels from content
- **WHEN** the power levels content is `{"invite": 50, "kick": "75", "ban": 100}`
- **THEN** the levels are `invite` 50, `kick` 75, `ban` 100 and `redact` 50

#### Scenario: Malformed level
- **WHEN** the power levels content is `{"kick": "high"}`
- **THEN** the `kick` level is 50

### Requirement: Member power level
A member's power level SHALL be `users[<id>]`, else `users_default`, else 0. In a room whose creators are recorded (room version 12 or later), a creator's power level SHALL be unlimited: higher than any number and equal only to another creator's.

#### Scenario: Users default
- **WHEN** the power levels are `{users_default: 10}` and `@b:s` has no entry in `users`
- **THEN** the power level of `@b:s` is 10

#### Scenario: Creator
- **WHEN** `@a:s` is a recorded creator and `users` gives `@a:s` level 0
- **THEN** the power level of `@a:s` is higher than 100

### Requirement: Moderation permission rule
When the power levels are unknown, every moderation action SHALL be allowed (the server decides). Otherwise, with U the user's level and T the target's: invite needs U ≥ `invite`; kick needs U ≥ `kick` and T < U; ban needs U ≥ `ban` and T < U; unban needs U ≥ `ban`, U ≥ `kick` and T < U. The user's own id is never a kick or ban target, nor is a user whose known membership is `ban` (unban applies instead).

#### Scenario: Moderator kicks a regular member
- **WHEN** the user has level 50, `kick` is 50 and `@b:s` has level 0
- **THEN** the user may kick `@b:s`

#### Scenario: Moderator cannot kick another moderator
- **WHEN** the user and `@b:s` both have level 50
- **THEN** the user may not kick or ban `@b:s`

#### Scenario: Creator bans an admin
- **WHEN** the user is a recorded creator and `@b:s` has level 100
- **THEN** the user may ban `@b:s`

#### Scenario: Banned user cannot be kicked
- **WHEN** `@b:s` is banned from the room and the user has level 100
- **THEN** the user may not kick or ban `@b:s`, and may unban them

#### Scenario: Invite at default level
- **WHEN** the power levels content is `{}` and the user has no entry in `users`
- **THEN** the user may invite and may not kick

### Requirement: Redaction permission rule
The user SHALL be allowed to redact their own message when they may send `m.room.redaction` (Send permission rule), and someone else's message when, in addition, their level is at least `redact`. Unknown power levels allow both.

#### Scenario: Redact another member's message without the level
- **WHEN** the user has level 0, `redact` is 50 and the message's sender is `@b:s`
- **THEN** the user may not redact the message

#### Scenario: Redact own message
- **WHEN** the user has level 0, `redact` is 50 and the message is the user's own
- **THEN** the user may redact the message

### Requirement: Power level change rule
The user SHALL be allowed to set a member's level to N when they may send the `m.room.power_levels` state event and N is at most their own level, and, for another member, that member's level is lower than theirs. A creator target's level SHALL never be changed. A creator user may set any non-creator to any level.

#### Scenario: Demote a lower member
- **WHEN** the user has level 100 and `@b:s` has level 50
- **THEN** the user may set `@b:s` to 0

#### Scenario: Promote above own level
- **WHEN** the user has level 50 and may send `m.room.power_levels`
- **THEN** the user may not set any member to 100

#### Scenario: Lower own level
- **WHEN** the user has level 100
- **THEN** the user may set their own level to 50

### Requirement: Notification levels
The room's power levels SHALL also hold the `notifications` levels of the `m.room.power_levels` content, keyed by notification kind. Values that are not power levels (see Send permission rule) count as absent, and an absent `room` level SHALL take the Matrix default 50. Empty power levels SHALL have `room` 50.

#### Scenario: Room notification level from content
- **WHEN** the power levels content is `{"notifications": {"room": 25}}`
- **THEN** the `room` notification level is 25

#### Scenario: Missing notifications
- **WHEN** the power levels content is `{"ban": 50}`
- **THEN** the `room` notification level is 50

#### Scenario: Malformed notification level
- **WHEN** the power levels content is `{"notifications": {"room": "all"}}`
- **THEN** the `room` notification level is 50

### Requirement: Required level change rule
Changing the level an action requires SHALL be allowed only when the user may send `m.room.power_levels` and neither the current nor the new level is above the user's own level. A creator user (room version 12 or later) SHALL have no limit. Unknown power levels SHALL allow it.

#### Scenario: New level above own
- **WHEN** the user has level 50 and asks to make `kick` require 100
- **THEN** the change is refused with `You cannot set a level above your own (50)`

#### Scenario: Current level above own
- **WHEN** the user has level 50 and `ban` requires 100
- **THEN** changing `ban` is refused with `You cannot change a level above your own (50)`

#### Scenario: Not allowed to change power levels
- **WHEN** the user has level 50 and `m.room.power_levels` requires 100 in Dev
- **THEN** the change is refused with `You need power level 100 to change permissions in Dev`

#### Scenario: Creator
- **WHEN** the user is a recorded creator and `ban` requires 100
- **THEN** changing `ban` to 150 is allowed
