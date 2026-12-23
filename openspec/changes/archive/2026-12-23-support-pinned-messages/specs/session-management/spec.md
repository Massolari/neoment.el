# Spec Delta

## ADDED Requirements

### Requirement: Cached pinned events
Each cached room SHALL hold `pinned_events`, the list of pinned event ids in order (an empty array when there are none), and restoring the session SHALL bring it back. A cached room without the key, or with a value that is not a list, SHALL load with no pinned events.

#### Scenario: Pins survive a restart
- **WHEN** a room with pinned events `$a`, `$b` is saved and the session is restored
- **THEN** the restored room's pinned events are `$a`, `$b`

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `pinned_events` key
- **THEN** the restored room has no pinned events, until a sync, the pinned list or a pin toggle brings them
