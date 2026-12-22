# Spec Delta

## MODIFIED Requirements

### Requirement: Refresh room state
`u` SHALL show `Refreshing state for <n>...` and `GET /rooms/<r>/state`, applying only tombstone, name, topic, avatar, canonical_alias, space.child, power_levels, create, join_rules, history_visibility and guest_access. The fetched state MUST NOT add timeline state messages. It then shows `State updated for <n>` or `No new state for <n>`. `<n>` SHALL be the room's display name, not its raw `name`. When the state changed, an open room info buffer of that room SHALL be re-rendered.

#### Scenario: No change
- **WHEN** the fetched state matches local state
- **THEN** `No new state for <n>` is shown

#### Scenario: Room named only by its alias
- **WHEN** the user presses `u` on a room with no explicit name and alias `#dev:s`
- **THEN** `Refreshing state for #dev:s...` is shown

#### Scenario: Refresh of an open room adds no messages
- **WHEN** the room is open and `u` fetches a state with a changed `m.room.topic` and an `m.room.canonical_alias`
- **THEN** the topic is updated and the room's timeline has no new state message

#### Scenario: Avatar changed
- **WHEN** the room's stored avatar is `mxc://s/old` and `u` fetches an `m.room.avatar` event with `url` `mxc://s/new`
- **THEN** the room's avatar becomes `mxc://s/new`, `State updated for <n>` is shown, and the room's timeline has no new state message

#### Scenario: Avatar removed
- **WHEN** the room's stored avatar is `mxc://s/old` and `u` fetches an `m.room.avatar` event with empty content
- **THEN** the room has no avatar, `State updated for <n>` is shown, and the room info shows `No image`

#### Scenario: Avatar unchanged
- **WHEN** the room's stored avatar is `mxc://s/a` and `u` fetches only an `m.room.avatar` event with `url` `mxc://s/a`
- **THEN** `No new state for <n>` is shown

#### Scenario: Open room info is re-rendered
- **WHEN** the room info buffer of the room is open and `u` fetches a changed `m.room.avatar`
- **THEN** that buffer is re-rendered and shows the new avatar state

#### Scenario: History visibility changed
- **WHEN** the room's history visibility is `shared` and `u` fetches an `m.room.history_visibility` event with `joined`
- **THEN** the room's history visibility becomes `joined` and `State updated for <n>` is shown

#### Scenario: Guest access changed
- **WHEN** the room's guest access is `forbidden` and `u` fetches an `m.room.guest_access` event with `can_join`
- **THEN** the room's guest access becomes `can_join` and `State updated for <n>` is shown
