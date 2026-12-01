# Spec Delta

## MODIFIED Requirements

### Requirement: Membership events and text
`m.room.member` `join` from outside paginated history SHALL add a member, and `leave`/`ban` SHALL remove one. A `join` or `invite` SHALL update the target's display name in that room, following the display name rule: a string `displayname` sets it, and a missing or non-string `displayname` clears it. `leave`, `ban` and `knock` SHALL leave the room name unchanged. Every membership event, history included, SHALL generate a state message `Membership: <target> <action>` using these actions:
- join, changed display name, changed avatar
- left, invite revoked / rejected, removed by, unbanned by, knock denied / retracted
- invited / re-invited / knock accepted
- banned / kicked and banned
- knocking / re-knocking

Other memberships produce no message. `<target>` and any `by <sender>` SHALL use the display names in the event's room, after the event's own name update.

#### Scenario: Kick
- **WHEN** a `leave` has prev `join` and the sender differs from the target
- **THEN** the text is `Membership: <target> was removed from the room by <sender>`

#### Scenario: Display name change
- **WHEN** a `join` has prev `join` with displayname A and new displayname B
- **THEN** the text is `Membership: B changed display name from A to B`

#### Scenario: Display name removed
- **WHEN** `@bob:s` has display name `Bob` in room `!r:s`, no global profile name is known, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and no `displayname`
- **THEN** the text is `Membership: @bob:s removed their display name`, and the display name of `@bob:s` in `!r:s` is `@bob:s`

#### Scenario: Leave keeps the room name
- **WHEN** `@bob:s` has display name `Bob` in room `!r:s` and a `leave` without `displayname` arrives for `@bob:s` in `!r:s`
- **THEN** the text is `Membership: Bob left the room`, and the display name of `@bob:s` in `!r:s` is still `Bob`

### Requirement: Display names and effective ids
Display names SHALL be kept per room. A member event from outside paginated history SHALL set the user's display name in its room unless a newer member event already set it there. A name learned from `joined_members` is current for that room: it replaces any name the room had, except one set by a live member event processed after the request started; a later live member event replaces it, but a member event from history SHALL NOT. A history member event MAY set the room name when the known one came from an older member event, or when none is known in that room and no global profile name is known for the user. A cleared name follows the same ordering as a set one. The display name of a user in a room is the room name when set; otherwise the global profile name; otherwise the user id. A member event from outside paginated history SHALL keep the global profile names fresh: for the user's own id it SHALL set the global name (newer wins), and for another user it SHALL forget a cached global name that differs from the event's name, so it is fetched again. When no global profile name is known, it is fetched asynchronously from `GET /profile/<user>/displayname` and cached client-wide. A failed fetch SHALL NOT stop a later member event from supplying the room name. A fetch that fails with HTTP 403 or 404 is final. Any other failure SHALL store no marker, and the name SHALL be fetched again no sooner than 60 seconds after the failure. Outside a room context the display name is the global profile name, otherwise the user id. A message's effective id for replying and reacting SHALL be `edit_data.id` when edited, otherwise `id`.

#### Scenario: React to edited message
- **WHEN** the user reacts to a message that was edited
- **THEN** the reaction targets the original event id

#### Scenario: Transient display-name failure
- **WHEN** a display-name fetch fails with a network error
- **THEN** no marker is stored, no new fetch starts within 60 seconds, and one starts afterwards when the name is needed

#### Scenario: Different names in two rooms
- **WHEN** a sync delivers a `join` for `@bob:s` with displayname `Bob A` in `!a:s`, and later a `join` for `@bob:s` with displayname `Bob B` in `!b:s`
- **THEN** the display name of `@bob:s` is `Bob A` in `!a:s` and `Bob B` in `!b:s`

#### Scenario: Global profile name as fallback
- **WHEN** room `!r:s` has no name for `@bob:s` and `GET /profile/@bob:s/displayname` returned `Bob Global`
- **THEN** the display name of `@bob:s` in `!r:s` is `Bob Global`

#### Scenario: Another room's name is not used
- **WHEN** `@bob:s` has display name `Bob A` in `!a:s`, and `!b:s` has no name for `@bob:s` and the profile fetch failed with 404
- **THEN** the display name of `@bob:s` in `!b:s` is `@bob:s`

#### Scenario: joined_members replaces a history name
- **WHEN** a history page set the name `Bob1` for `@bob:s` in `!r:s`, and `GET /rooms/!r:s/joined_members` then returns `@bob:s` with `display_name` `Bob2`
- **THEN** the display name of `@bob:s` in `!r:s` is `Bob2`

#### Scenario: joined_members keeps a live rename in flight
- **WHEN** `GET /rooms/!r:s/joined_members` is in flight, a sync then delivers a `join` for `@bob:s` with displayname `Bob2`, and the response returns `@bob:s` with `display_name` `Bob1`
- **THEN** the display name of `@bob:s` in `!r:s` is `Bob2`

#### Scenario: Profile name beats a history name in an empty room
- **WHEN** the profile name of `@bob:s` is `Bob2`, `!r:s` has no name for `@bob:s`, and a history page delivers a `join` for `@bob:s` with displayname `Bob1`
- **THEN** the display name of `@bob:s` is `Bob2`, in `!r:s` too

#### Scenario: Own rename from another client
- **WHEN** the user's profile name `Old Me` is cached and a sync delivers a `join` for the user's own id with displayname `New Me`
- **THEN** the user's display name outside a room context (the room-list header) is `New Me`

#### Scenario: Removal forgets a stale profile name
- **WHEN** the profile name `Bob` of `@bob:s` is cached, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and no `displayname`
- **THEN** the display name of `@bob:s` in `!r:s` is `@bob:s` until a new profile fetch returns a name, and the profile is fetched again

#### Scenario: Older removal in history
- **WHEN** `@bob:s` has display name `Bob2` in `!r:s` from a sync at ts 2000, and a history page delivers a `join` for `@bob:s` at ts 100 without `displayname`
- **THEN** the display name of `@bob:s` in `!r:s` is still `Bob2`

## ADDED Requirements

### Requirement: Room context for display names
Every display name shown for something that belongs to a room (timeline, state texts, room names, room list, room info, reactions, compose, notifications) SHALL be that user's display name in that room. An invited room SHALL use the names from its stripped member state. The user's own name in the room-list header is shown outside a room context.

#### Scenario: Timeline uses the room name
- **WHEN** `@bob:s` is `Bob A` in `!a:s` and `Bob B` in `!b:s`, and `@bob:s` sends a message in `!a:s`
- **THEN** the room buffer of `!a:s` shows `Bob A` in the margin, and a desktop notification for it has the sender `Bob A`

#### Scenario: Room name from members
- **WHEN** a direct room `!d:s` has no name, alias or heroes, and its other member `@bob:s` is `Bobby` in `!d:s` and `Bob` in another room with a newer member event
- **THEN** the display name of `!d:s` is `Bobby`

#### Scenario: Left room message
- **WHEN** a sync reports that `@mod:s` (`Moderator` in `!r:s`) removed the user from `!r:s`
- **THEN** the acknowledgement text says the user was removed from the room by `Moderator`
