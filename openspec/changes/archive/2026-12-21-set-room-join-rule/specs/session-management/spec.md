# Spec Delta

## ADDED Requirements

### Requirement: Cached join rules and room version
Each cached room in `cache.json` SHALL also hold `join_rules` (the rule and its allowed spaces, or `null` when unknown) and `room_version` (or `null`), and restoring the session SHALL bring them back. A cached room without a `join_rules` key SHALL load with unknown join rules. A cached room without a `room_version` key SHALL load with unknown creators, so that its create event is fetched again on open.

#### Scenario: Join rules survive a restart
- **WHEN** a room with join rule `restricted` allowing `!space:s` and room version `10` is saved and the session is restored
- **THEN** the restored room has join rule `restricted` allowing `!space:s` and room version `10`

#### Scenario: Cache without join rules
- **WHEN** a cached room has no `join_rules` key
- **THEN** the restored room's join rules are unknown

#### Scenario: Cache without a room version
- **WHEN** a cached room has `creators_known` true and `room_type` but no `room_version` key
- **THEN** the restored room's creators are unknown, so opening it fetches `m.room.create`
