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
When a room is opened and its creators are unknown, the client SHALL fetch `GET /rooms/<r>/state/m.room.create/`, independently of the power levels, and apply it like the sync event, which makes the creators known. Errors leave them unknown, with no error shown. Creators a sync set while the request was in flight SHALL NOT be replaced. When the creators change the room's buffers SHALL re-render.

#### Scenario: Creators unknown while power levels are known
- **WHEN** a room with power levels known from sync but creators unknown (an older cache) is opened, and the fetched `m.room.create` makes the user a creator of a version 12 room
- **THEN** only the create event is requested and the room's buffer re-renders without the read-only notice

#### Scenario: Known power levels are not fetched
- **WHEN** a room whose power levels and creators are known is opened
- **THEN** no request is sent

### Requirement: Refreshed room state includes permissions
Refreshing a room's state from the room list SHALL also apply its `m.room.power_levels` and `m.room.create` events, through the same handling as sync. When the power levels or creators change, the room's buffers SHALL re-render.

#### Scenario: Power levels changed by a state refresh
- **WHEN** the user refreshes the state of a room and the fetched state has `m.room.power_levels` with `events_default` 50 for a user at level 0
- **THEN** `State updated for <room>` is shown, the room's power levels hold `events_default` 50 and its buffer re-renders
