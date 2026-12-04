# Spec Delta

## ADDED Requirements

### Requirement: Cached power levels
Each cached room in `cache.json` SHALL also hold `power_levels`, `creators` and `creators_known`, and restoring the session SHALL bring them back. Unknown power levels SHALL be saved as `null`. Empty but known power levels SHALL stay known after a restore. A cached room without a `power_levels` key SHALL load with unknown power levels, and one without a `creators_known` key SHALL load with unknown creators.

#### Scenario: Power levels survive a restart
- **WHEN** a room with power levels `{events_default: 50}` is saved and the session is restored
- **THEN** the restored room has power levels `{events_default: 50}` and the user at level 0 cannot send `m.room.message`

#### Scenario: Empty power levels survive a restart
- **WHEN** a room with empty but known power levels is saved and the session is restored
- **THEN** the restored room's power levels are known and empty, and opening it sends no power-levels request

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `power_levels` key
- **THEN** the restored room's power levels are unknown

#### Scenario: Cache without known creators
- **WHEN** a cached room has `power_levels` but no `creators_known` key
- **THEN** the restored room's power levels are known and its creators are unknown, so opening it fetches `m.room.create`

#### Scenario: Creators survive a restart
- **WHEN** a version 12 room with creators `@a:s` is saved and the session is restored
- **THEN** the restored room's creators are `@a:s` and are known
