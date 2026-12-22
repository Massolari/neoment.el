# Spec Delta

## MODIFIED Requirements

### Requirement: Global profile names from member events
A member event from outside paginated history SHALL keep the global profile names fresh: for any user, the user's own id included, it SHALL forget a cached global name that differs from the event's name, so it is fetched again. A member event SHALL NOT set a global name, because its name may be a room-specific nickname.

#### Scenario: Own rename from another client
- **WHEN** the user's profile name `Old Me` is cached and a sync delivers a `join` for the user's own id with displayname `New Me`
- **THEN** the cached global name is forgotten and fetched again, and once the fetch returns `New Me` the user's display name outside a room context (the room-list header) is `New Me`

#### Scenario: Own room nickname does not become the global name
- **WHEN** the user's profile name `Me` is cached, the profile endpoint returns `Me`, and a sync delivers a `join` for the user's own id in `!r:s` with displayname `Captain`
- **THEN** the user's name in `!r:s` is `Captain`, and the room-list header and rooms without a room name for the user show `Me`

#### Scenario: Removal forgets a stale profile name
- **WHEN** the profile name `Bob` of `@bob:s` is cached, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and no `displayname`
- **THEN** the display name of `@bob:s` in `!r:s` is `@bob:s` until a new profile fetch returns a name, and the profile is fetched again
