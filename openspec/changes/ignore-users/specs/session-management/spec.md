# Spec Delta

## MODIFIED Requirements

### Requirement: Compact room cache
`cache.json` SHALL hold `sync_token`, `invited_rooms`, `knocked_rooms` and `rooms`. Each room in `invited_rooms` SHALL keep only id, name, alias, topic, members, avatar_url and inviter. `knocked_rooms` SHALL map each knocked room id to its name. Each room in `rooms` SHALL keep only the fields listed in "Compact joined room fields", with only its last message; its `events`, `pending_events` and `typing` SHALL be empty, `is_tracked` SHALL be false, and `prev_batch` SHALL NOT be saved.

#### Scenario: Room with many messages saved
- **WHEN** a tracked room with 50 loaded messages is saved
- **THEN** the cached room contains exactly one message and `is_tracked` is false

#### Scenario: Saved invited room fields
- **WHEN** an invited room is saved
- **THEN** the cached invited room has exactly the keys id, name, alias, topic, members, avatar_url and inviter

#### Scenario: Knocked rooms survive a restart
- **WHEN** knocked room `!club:s` named `Club` is saved and the cache is loaded into a new client
- **THEN** `!club:s` is knocked with name `Club` in the new client

#### Scenario: Cache written before knocking existed
- **WHEN** a cache without `knocked_rooms` is loaded
- **THEN** it loads without error and no room is knocked

#### Scenario: Cache written before invites kept their inviter
- **WHEN** a cache whose invited rooms have no `inviter` is loaded
- **THEN** it loads without error and those invited rooms have no inviter

## ADDED Requirements

### Requirement: Cached ignored users
`cache.json` SHALL also hold `ignored_users`, the list of ignored user ids, saved and loaded with the rest of the cache. A cache without `ignored_users` SHALL load with the ignored list unknown (see `ignored-users`).

#### Scenario: Ignored users survive a restart
- **WHEN** `@b:s` is ignored, the cache is saved and loaded into a new client
- **THEN** `@b:s` is ignored in the new client

#### Scenario: Cache written before ignoring existed
- **WHEN** a cache without `ignored_users` is loaded
- **THEN** it loads without error and the ignored list is unknown
