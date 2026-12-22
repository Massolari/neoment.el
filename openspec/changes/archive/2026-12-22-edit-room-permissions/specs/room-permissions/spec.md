# Spec Delta

## ADDED Requirements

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
