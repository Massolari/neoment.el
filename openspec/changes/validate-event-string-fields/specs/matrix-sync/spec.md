# Spec Delta

## ADDED Requirements

### Requirement: Invited room non-string fields count as absent
In an invite's stripped state, the `m.room.name` `name`, `m.room.canonical_alias` `alias`, `m.room.topic` `topic` and `m.room.avatar` `url` SHALL be used only when they are strings. Any other value SHALL be treated as absent: the name stays the room id (the display name comes from members), no alias, the topic `""`, no avatar URL. Rendering the room list or room info for the invite, and saving the session, SHALL signal no error.

#### Scenario: Invite with a non-string name and alias
- **WHEN** an invite's stripped state has `m.room.name` with `name` `5` and `m.room.canonical_alias` with `alias` `{"a": 1}`, and a `join` member `@bob:s` with displayname `Bob`
- **THEN** the name counts as absent, so the invited room keeps its room id as its name and its display name, taken from its members, is `Bob`; it has no alias, and rendering the room list signals no error

#### Scenario: Invite with a non-string topic
- **WHEN** an invite's stripped state has `m.room.topic` with `topic` `5` or `["x"]`
- **THEN** the invited room's topic is `""`, and rendering room info and saving the session signal no error

#### Scenario: Invite with a non-string avatar url
- **WHEN** an invite's stripped state has `m.room.avatar` with `url` `5` or `{"a": 1}`
- **THEN** the invited room has no avatar url, and rendering room info and saving the session signal no error
