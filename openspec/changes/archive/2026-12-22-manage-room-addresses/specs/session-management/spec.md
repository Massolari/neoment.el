# Spec Delta

## ADDED Requirements

### Requirement: Cached published addresses
Each cached room in `cache.json` SHALL hold `canonical_alias`, the room's main address (or `null`) and alternative addresses, or `null` when unknown, and restoring the session SHALL bring them back. A cached room without the key SHALL load with unknown published addresses. The local addresses and the room directory visibility SHALL NOT be cached.

#### Scenario: Published addresses survive a restart
- **WHEN** a room with main address `#dev:s` and alternative `#d:s` is saved and the session is restored
- **THEN** the restored room has main address `#dev:s` and alternative `#d:s`

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `canonical_alias` key
- **THEN** the restored room's published addresses are unknown and its `aliases` are still restored

#### Scenario: Directory visibility not cached
- **WHEN** a room known to be in the room directory is saved and the session is restored
- **THEN** the restored room's directory visibility is unknown
