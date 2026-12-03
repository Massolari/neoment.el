# Spec Delta

## MODIFIED Requirements

### Requirement: Invited rooms
For each room in `rooms.invite`, the client SHALL read stripped `invite_state.events`:
- `m.room.name` → name, when not empty
- `m.room.canonical_alias` → alias = the alias, or the first `alt_aliases` entry
- `m.room.topic` → topic
- `m.room.avatar` → avatar_url
- `m.room.member` with `join` → member, using displayname when it is a string, otherwise the member's id; a member event whose `state_key` is not a string is ignored

#### Scenario: Invite named by alias
- **WHEN** an invite has only a canonical alias `#dev:example.org`
- **THEN** the invited room's display name is `#dev:example.org`

#### Scenario: Invited member with a non-string display name
- **WHEN** an invite `!i:s` has no name or alias, and its stripped state has a `join` for `@bob:s` with `displayname` `5` and a `join` for `@carol:s` with displayname `Carol`
- **THEN** the invited room's display name is `@bob:s, Carol`, and no error is signaled when the room list or room info renders the invite

#### Scenario: Invited member with a non-string state key
- **WHEN** an invite's stripped state has a `join` member event whose `state_key` is `5`
- **THEN** the invited room gains no member from it, and saving the session signals no error
