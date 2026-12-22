# Spec Delta

## ADDED Requirements

### Requirement: Cached notification levels
Cached power levels SHALL include the `notifications` levels, and restoring the session SHALL bring them back. Cached power levels without a `notifications` key (from an older version) SHALL load as unknown, so they are fetched again when the room or its room info is opened.

#### Scenario: Notification levels survive a restart
- **WHEN** a room with power levels `{notifications: {room: 100}}` is saved and the session is restored
- **THEN** the restored room's `room` notification level is 100

#### Scenario: Cache without notification levels
- **WHEN** a cached room's `power_levels` has `state_default` and `redact` but no `notifications` key
- **THEN** the restored room's power levels are unknown, and opening the room fetches them
