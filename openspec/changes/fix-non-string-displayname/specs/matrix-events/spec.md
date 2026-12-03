# Spec Delta

## ADDED Requirements

### Requirement: Non-string display names in membership text
When the membership text of an `m.room.member` event is chosen and built, a `displayname` or `unsigned.prev_content.displayname` that is not a string SHALL count as absent, exactly as if the field were missing. Processing such an event SHALL NOT cause an error.

#### Scenario: Display name changed to a non-string
- **WHEN** `@bob:s` has display name `Bob` in room `!r:s`, no global profile name is known, and a sync delivers a `join` for `@bob:s` in `!r:s` with prev displayname `Bob` and `displayname` `5`
- **THEN** the text is `Membership: @bob:s removed their display name`, the display name of `@bob:s` in `!r:s` is `@bob:s`, and no error is signaled

#### Scenario: Display name changed from a non-string
- **WHEN** a `join` for `@t:s` has prev `join` with displayname `5` and new displayname `T`
- **THEN** the text is `Membership: T changed display name to T`

#### Scenario: Non-string display name on both sides
- **WHEN** a `join` for `@t:s` has prev `join` with displayname `5`, new displayname `true`, and the same avatar_url
- **THEN** no membership message is added, and no error is signaled

## MODIFIED Requirements

### Requirement: Unchanged join
A `join` whose previous membership is `join` and whose `displayname` and `avatar_url` both equal the previous ones (a display name that is absent or not a string counts as absent) SHALL produce no state message. Its display name in the room SHALL still be updated following the display name rule, and a live one SHALL still keep the target a member. When that update changes the display name stored for the room, the room SHALL be reported as changed so the new name is rendered.

#### Scenario: Profile re-sent without visible change
- **WHEN** a `join` for `@t:s` has prev `join` with the same displayname `T` and the same avatar_url
- **THEN** no membership message is added to the timeline, and `@t:s` is still a member

#### Scenario: Unchanged join still records the display name
- **WHEN** the display name of `@t:s` in room `!r:s` is unknown and a live `join` for `@t:s` in `!r:s` arrives with prev `join`, both with displayname `T` and no avatar_url
- **THEN** no membership message is added, and the display name of `@t:s` in `!r:s` is `T`
- **AND** the room is reported as changed

#### Scenario: Unchanged join with an already known name
- **WHEN** the display name of `@t:s` in room `!r:s` is already `T` and a `join` in `!r:s` for `@t:s` arrives with prev `join`, both with displayname `T`
- **THEN** no membership message is added and the room is not reported as changed

#### Scenario: Unchanged join in paginated history
- **WHEN** a `join` for `@t:s` with prev `join`, both with displayname `T`, comes from paginated history
- **THEN** it fills in the room display name of `@t:s` when neither a room nor a global profile name is known, but never replaces a room name stored with timestamp 0 (from `joined_members`)
