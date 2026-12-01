## MODIFIED Requirements

### Requirement: Membership events and text
`m.room.member` `join` from outside paginated history SHALL add a member, and `leave`/`ban` SHALL remove one. The display name is updated when present, following the display name rule. Every membership event, history included, except an unchanged join (see Unchanged join), SHALL generate a state message `Membership: <target> <action>` using these actions:
- join, changed display name, changed avatar
- left, invite revoked / rejected, removed by, unbanned by, knock denied / retracted
- invited / re-invited / knock accepted
- banned / kicked and banned
- knocking / re-knocking

Other memberships produce no message.

#### Scenario: Kick
- **WHEN** a `leave` has prev `join` and the sender differs from the target
- **THEN** the text is `Membership: <target> was removed from the room by <sender>`

#### Scenario: Display name change
- **WHEN** a `join` has prev `join` with displayname A and new displayname B
- **THEN** the text is `Membership: B changed display name from A to B`

#### Scenario: Join without previous content
- **WHEN** a `join` has no `unsigned.prev_content`
- **THEN** the text is `Membership: <target> joined the room`

## ADDED Requirements

### Requirement: Unchanged join
A `join` whose previous membership is `join` and whose `displayname` and `avatar_url` both equal the previous ones (absent counts as equal to absent) SHALL produce no state message. Its display name SHALL still be updated following the display name rule, and a live one SHALL still keep the target a member. When that update changes the stored display name, the room SHALL be reported as changed so the new name is rendered.

#### Scenario: Profile re-sent without visible change
- **WHEN** a `join` for `@t:s` has prev `join` with the same displayname `T` and the same avatar_url
- **THEN** no membership message is added to the timeline, and `@t:s` is still a member

#### Scenario: Unchanged join still records the display name
- **WHEN** the display name of `@t:s` is unknown and a live `join` for `@t:s` arrives with prev `join`, both with displayname `T` and no avatar_url
- **THEN** no membership message is added, and the display name of `@t:s` is `T`
- **AND** the room is reported as changed

#### Scenario: Unchanged join with an already known name
- **WHEN** the display name of `@t:s` is already `T` and a `join` for `@t:s` arrives with prev `join`, both with displayname `T`
- **THEN** no membership message is added and the room is not reported as changed

#### Scenario: Unchanged join in paginated history
- **WHEN** a `join` for `@t:s` with prev `join`, both with displayname `T`, comes from paginated history
- **THEN** it fills in the display name of `@t:s` when unknown, but never replaces a name stored with timestamp 0 (from `joined_members` or the profile)
