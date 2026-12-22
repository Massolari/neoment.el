# Spec Delta

## MODIFIED Requirements

### Requirement: Global profile names from member events
A member event from outside paginated history SHALL keep the global profile names fresh. For another user it SHALL forget a cached global name that differs from the event's name. For the user's own id it SHALL keep the cached name and, when the event renamed the user (no previous content, or a different previous `displayname`) to a name differing from it, fetch the profile name again (deduplicated, with retry cooldown). A member event SHALL NOT set a global name, as it may be a room nickname.

#### Scenario: Own rename from another client
- **WHEN** the user's profile name `Old Me` is cached and a sync delivers a `join` for the user's own id with displayname `New Me` and previous displayname `Old Me`
- **THEN** the profile name is fetched again, the room-list header shows `Old Me` meanwhile, and once the fetch returns `New Me` it shows `New Me`

#### Scenario: Own room nickname does not become the global name
- **WHEN** the user's profile name `Me` is cached, the profile endpoint returns `Me`, and a sync delivers a `join` for the user's own id in `!r:s` with displayname `Captain`
- **THEN** the user's name in `!r:s` is `Captain`, and the room-list header and rooms without a room name for the user show `Me`, never the user id, even when the profile fetch fails

#### Scenario: Own avatar change in a room with a nickname
- **WHEN** the user's profile name `Me` is cached and a sync delivers a `join` for the user's own id in `!r:s` with displayname `Captain` and previous displayname `Captain`
- **THEN** no profile fetch is made and the room-list header shows `Me`

#### Scenario: Removal forgets a stale profile name
- **WHEN** the profile name `Bob` of `@bob:s` is cached, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and no `displayname`
- **THEN** the display name of `@bob:s` in `!r:s` is `@bob:s` until a new profile fetch returns a name, and the profile is fetched again
