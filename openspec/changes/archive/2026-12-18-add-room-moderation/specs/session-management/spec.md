# Spec Delta

## ADDED Requirements

### Requirement: Cached moderation levels
Cached power levels SHALL include the `invite`, `kick`, `ban` and `redact` levels, and restoring the session SHALL bring them back. Cached power levels without a `redact` key (from an older version) SHALL load as unknown, so they are fetched again when the room is opened.

#### Scenario: Moderation levels survive a restart
- **WHEN** a room with power levels `{kick: 75, ban: 100}` is saved and the session is restored
- **THEN** the restored room's `kick` level is 75 and its `ban` level is 100

#### Scenario: Cache without moderation levels
- **WHEN** a cached room's `power_levels` has `state_default` but no `redact` key
- **THEN** the restored room's power levels are unknown, and opening the room fetches them
