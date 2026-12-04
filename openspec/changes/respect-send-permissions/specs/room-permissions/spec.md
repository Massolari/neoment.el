# Spec Delta

## Purpose

Tracks each joined room's power levels and decides whether the user may send a given event type in it, so the client can refuse actions the server would reject.

## ADDED Requirements

### Requirement: Power levels state
The client SHALL keep the content of a joined room's latest `m.room.power_levels` state event (state key `""`) from sync state blocks and timelines. A power-levels event in paginated history MUST NOT replace it. A redacted power-levels event (empty content) SHALL replace it with empty content.

#### Scenario: Power levels from sync
- **WHEN** a sync delivers `m.room.power_levels` with `events_default` 50 for a joined room
- **THEN** the room's power levels hold `events_default` 50

#### Scenario: History does not replace current power levels
- **WHEN** a room has power levels with `events_default` 0 and a history page contains an older `m.room.power_levels` with `events_default` 50
- **THEN** the room's power levels still hold `events_default` 0

#### Scenario: Power-levels change adds no timeline message
- **WHEN** a sync timeline delivers an `m.room.power_levels` event
- **THEN** no timeline message is added for it

### Requirement: Room creators
For a room whose `m.room.create` content has a `room_version` that is an integer string of 12 or more, the client SHALL record the creators: the create event's sender plus the user ids in `additional_creators`. For other room versions it SHALL record no creators.

#### Scenario: Version 12 room
- **WHEN** an `m.room.create` from `@a:s` with `room_version` `"12"` and `additional_creators` `["@b:s"]` is applied
- **THEN** the room's creators are `@a:s` and `@b:s`

#### Scenario: Older room version
- **WHEN** an `m.room.create` from `@a:s` with `room_version` `"10"` is applied
- **THEN** the room has no creators

### Requirement: Send permission rule
The client SHALL treat the user as allowed to send event type T in a room exactly when: the power levels are unknown, the user is a creator, or the user's level is at least T's required level. The user's level is `users[<user>]`, else `users_default`, else 0. T's required level is `events[T]`, else `events_default`, else 0. Integers and strings holding an integer count as levels; other values count as absent.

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

#### Scenario: Creator of a version 12 room
- **WHEN** the user is a recorded creator of the room and the power levels are `{events_default: 100}`
- **THEN** the user may send `m.room.message`

### Requirement: Fetch unknown power levels
When a room is opened and its power levels are unknown, the client SHALL fetch `GET /rooms/<r>/state/m.room.power_levels/` and `GET /rooms/<r>/state/m.room.create/` and apply them like the sync events. A `404` for power levels SHALL record empty power levels. Other errors leave them unknown, with no error shown. When the data arrives the room's buffers SHALL re-render.

#### Scenario: Restored room without cached power levels
- **WHEN** a room restored from a cache without power levels is opened and the fetch returns `events_default` 50 for a user at level 0
- **THEN** the room's buffer re-renders with the read-only notice

#### Scenario: Known power levels are not fetched
- **WHEN** a room whose power levels are known is opened
- **THEN** no power-levels request is sent

#### Scenario: Power levels not found
- **WHEN** the power-levels fetch returns `404`
- **THEN** the room's power levels are empty and the user may send `m.room.message`
