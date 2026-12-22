# Spec Delta

## ADDED Requirements

### Requirement: Published addresses state
The client SHALL keep a joined room's published addresses apart: the main address (`alias`, or none) and the alternative addresses (`alt_aliases`), each trimmed, blank entries ignored. They SHALL be unknown until an `m.room.canonical_alias` event is seen or fetched. Sync state blocks, timelines and the room-list state refresh set them; history pages SHALL NOT.

#### Scenario: Main and alternative addresses
- **WHEN** a sync delivers `m.room.canonical_alias` with `{"alias":"#dev:s","alt_aliases":["#d:s"]}`
- **THEN** the room's main address is `#dev:s` and its alternative addresses are `#d:s`

#### Scenario: Alternatives without a main address
- **WHEN** a sync delivers `m.room.canonical_alias` with `{"alt_aliases":["#d:s"]}`
- **THEN** the room has no main address and its alternative addresses are `#d:s`

#### Scenario: History page
- **WHEN** a history page holds an older `m.room.canonical_alias` event
- **THEN** the room's published addresses are unchanged
