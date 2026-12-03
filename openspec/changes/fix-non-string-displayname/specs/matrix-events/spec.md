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
