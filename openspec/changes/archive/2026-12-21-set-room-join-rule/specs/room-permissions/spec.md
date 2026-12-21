# Spec Delta

## MODIFIED Requirements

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
