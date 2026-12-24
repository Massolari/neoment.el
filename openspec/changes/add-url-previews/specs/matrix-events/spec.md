# Spec Delta

## ADDED Requirements

### Requirement: Room encryption state
A joined room's encryption SHALL be unknown, encrypted or unencrypted. An `m.room.encryption` event with an empty state key, from a state block, the live timeline or a history page, SHALL make the room encrypted, whatever its content, since encryption cannot be turned off. A room SHALL become unencrypted only when the client fetches its `m.room.encryption` state and gets 404.

#### Scenario: Encryption in the state block
- **WHEN** the sync state block of `!r:s` contains an `m.room.encryption` event with state key `""`
- **THEN** `!r:s` is encrypted

#### Scenario: Encryption from history
- **WHEN** a history page of an unencrypted-or-unknown room contains an `m.room.encryption` event with state key `""`
- **THEN** the room is encrypted

#### Scenario: Encryption turned on later
- **GIVEN** the room `!r:s` is unencrypted
- **WHEN** a live `m.room.encryption` event arrives for it
- **THEN** `!r:s` is encrypted

#### Scenario: Non-empty state key ignored
- **WHEN** an `m.room.encryption` event with state key `x` arrives
- **THEN** the room's encryption is unchanged

#### Scenario: Fetched state not found
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** the client fetches `/rooms/!r:s/state/m.room.encryption/` and gets `404 M_NOT_FOUND`
- **THEN** `!r:s` is unencrypted

#### Scenario: Fetched state found
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** the client fetches `/rooms/!r:s/state/m.room.encryption/` and gets 200
- **THEN** `!r:s` is encrypted

#### Scenario: Late fetch does not downgrade
- **GIVEN** the client started fetching the encryption of `!r:s`
- **WHEN** a sync makes `!r:s` encrypted and the fetch then answers 404
- **THEN** `!r:s` stays encrypted

### Requirement: Room encryption from a state refresh
A room-list state refresh SHALL apply `m.room.encryption` events like the other refreshed state types. When a successful refresh returns no `m.room.encryption` event with an empty state key, the room SHALL become unencrypted, unless it is already encrypted.

#### Scenario: Refresh without encryption
- **GIVEN** the encryption of `!r:s` is unknown
- **WHEN** a state refresh of `!r:s` succeeds and returns no `m.room.encryption` event
- **THEN** `!r:s` is unencrypted

#### Scenario: Refresh with encryption
- **WHEN** a state refresh of `!r:s` returns an `m.room.encryption` event with state key `""`
- **THEN** `!r:s` is encrypted and the refresh reports `State updated` if it was not encrypted before

#### Scenario: Refresh never downgrades
- **GIVEN** `!r:s` is encrypted
- **WHEN** a state refresh returns no `m.room.encryption` event
- **THEN** `!r:s` stays encrypted
