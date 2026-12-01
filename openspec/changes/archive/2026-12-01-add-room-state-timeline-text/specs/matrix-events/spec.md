## ADDED Requirements

### Requirement: Room state timeline text
`m.room.name`, `m.room.topic`, `m.room.avatar` and `m.room.tombstone` events from a timeline SHALL add a state message in the alias text style, where `<sender>` is the sender's display name: `<sender> set the room name to <name>`, `<sender> set the room topic to <topic>` (both on one trimmed line), `<sender> changed the room avatar`, `<sender> upgraded the room`. A missing or blank name or topic, or a missing or empty avatar `url`, SHALL give `<sender> removed the room name|topic|avatar`.

#### Scenario: Room renamed
- **WHEN** Alice sends an `m.room.name` with name `Dev` in a sync timeline of a tracked room
- **THEN** the timeline has the state message `Alice set the room name to Dev`, and the room name is `Dev`

#### Scenario: Room name removed
- **WHEN** Alice sends an `m.room.name` with an empty `name`
- **THEN** the state message is `Alice removed the room name`

#### Scenario: Multi-line topic
- **WHEN** Alice sends an `m.room.topic` with topic `Line one\nLine two`
- **THEN** the state message is `Alice set the room topic to Line one Line two`, and the room topic keeps its newline

#### Scenario: Multi-line name
- **WHEN** Alice sends an `m.room.name` with name `Dev\nTeam`
- **THEN** the state message is `Alice set the room name to Dev Team`

#### Scenario: Topic removed
- **WHEN** Alice sends an `m.room.topic` with an empty `topic`
- **THEN** the state message is `Alice removed the room topic`

#### Scenario: Blank topic
- **WHEN** Alice sends an `m.room.topic` with topic `\n`, and later one with topic `Hello\n`
- **THEN** the state messages are `Alice removed the room topic` and then `Alice set the room topic to Hello`

#### Scenario: Avatar changed and removed
- **WHEN** Alice sends an `m.room.avatar` with url `mxc://s/a`, and later one without `url`
- **THEN** the state messages are `Alice changed the room avatar` and then `Alice removed the room avatar`

#### Scenario: Room upgraded
- **WHEN** Alice sends an `m.room.tombstone` with replacement room `!new:s`
- **THEN** the state message is `Alice upgraded the room`, and the tombstone lines still show the body and `!new:s`

#### Scenario: Room state text in history
- **WHEN** the room is named `New` and a history page `chunk` delivers an older `m.room.name` with name `Old` from Alice
- **THEN** the state message `Alice set the room name to Old` is in the timeline, and the room name is still `New`

#### Scenario: Untracked room keeps no room state text
- **WHEN** an untracked room receives an `m.room.topic` in a sync timeline
- **THEN** the topic is updated, and the room's stored messages and last message are unchanged

### Requirement: State blocks add no timeline messages
State events from a state block — `state.events` of `/sync`, `state` of `GET /rooms/<r>/messages`, and the response of `GET /rooms/<r>/state` — SHALL update the room as their rules say but MUST NOT add any state message (name, topic, avatar, tombstone, alias or membership text). Such an event MUST NOT be recorded as seen, so it still adds its message if it later arrives in a timeline or history `chunk`.

#### Scenario: Old join in a limited sync's state block
- **WHEN** a tracked room gets a limited sync whose `state.events` holds `@bob:s`'s `join` from ts 100 and whose timeline holds a message from `@bob:s`
- **THEN** `@bob:s` is a member and the timeline has no `Membership: … joined the room` message

#### Scenario: Room name in the state block
- **WHEN** a tracked room gets a sync whose `state.events` holds an `m.room.name` with name `Dev`
- **THEN** the room name is `Dev` and no state message is added

#### Scenario: State block event later in history
- **WHEN** an `m.room.canonical_alias` `$a` arrived in a sync's `state.events`, and a later history page `chunk` delivers `$a`
- **THEN** the state message `<sender> set the room aliases to …` is in the timeline

#### Scenario: State of a history page
- **WHEN** a history page has an `m.room.member` `join` for `@carol:s` in its `state` and not in its `chunk`
- **THEN** no `Membership:` message for `@carol:s` is added

### Requirement: Redacted room state text
An `m.room.name`, `m.room.topic` or `m.room.avatar` event that arrived redacted (`unsigned.redacted_because`) SHALL show the redacted message text instead of its room state text: `[Redacted]`, with ` by <redactor>` and `: <reason>` as for messages. A later redaction of such an event SHALL replace its state message with that text.

#### Scenario: Topic event arrived redacted
- **WHEN** an `m.room.topic` from Alice arrives with empty content and `unsigned.redacted_because` from Bob with reason `spam`
- **THEN** the state message is `[Redacted by Bob: spam]`, not `Alice removed the room topic`

#### Scenario: Topic event redacted live
- **WHEN** the timeline has `Alice set the room topic to Hi` for `$t`, and Alice then redacts `$t`
- **THEN** the state message of `$t` becomes `[Redacted]`

### Requirement: State block events and their dependants
A history page's `state` SHALL be applied before its `chunk`, so the chunk's state messages use the display names from the page's member events. A redaction of an event seen only in a state block SHALL be dropped rather than kept pending. Pending events released by a state-block event SHALL be handled as timeline events.

#### Scenario: State of a history page names the chunk's senders
- **WHEN** a history page's `state` holds the `join` of `@erin:s` with displayname `Erin`, and its `chunk` holds her `m.room.name` with name `X`
- **THEN** the state message is `Erin set the room name to X`

#### Scenario: Redaction of a state block event
- **WHEN** an `m.room.name` `$n` arrived only in a state block, and a redaction of `$n` then arrives
- **THEN** the redaction is not kept pending, and `$n` still adds its state message if a later history `chunk` delivers it

#### Scenario: Pending event released by a state block event
- **WHEN** a redaction of `$n` is pending, and `$n` then arrives in a state block
- **THEN** the redaction is handled as a timeline event and recorded as seen

## MODIFIED Requirements

### Requirement: Canonical alias handling
`m.room.canonical_alias` SHALL set `aliases = [alias] + alt_aliases`, each shown on one trimmed line, ignoring blank entries. It MUST NOT change the room's explicit name. When it comes from a timeline, it SHALL also add a state message: `<sender> set the room aliases to <a, b>`, or `<sender> removed the room aliases` when the alias list is empty.

#### Scenario: Aliases removed
- **WHEN** a canonical alias event has no alias and no alt_aliases
- **THEN** a state message `<sender> removed the room aliases` is added

#### Scenario: Alias changed on an unnamed room
- **WHEN** a room without an explicit name has alias `#old:s` and a canonical alias event sets the alias to `#new:s`
- **THEN** its display name is `#new:s`

#### Scenario: Alias removed from an unnamed room
- **WHEN** a room without an explicit name has alias `#old:s` and a canonical alias event has no alias and no alt_aliases
- **THEN** its display name no longer is `#old:s` and comes from heroes or members instead

#### Scenario: Alias does not replace an explicit name
- **WHEN** a room named `dev` receives a canonical alias event with alias `#dev:s`
- **THEN** its display name stays `dev`

### Requirement: Membership events and text
`m.room.member` `join` from outside paginated history SHALL add a member, and `leave`/`ban` SHALL remove one. The display name is updated when present, following the display name rule. Every membership event from a timeline, history `chunk` included, SHALL generate a state message `Membership: <target> <action>` using these actions:
- join, changed display name, changed avatar
- left, invite revoked / rejected, removed by, unbanned by, knock denied / retracted
- invited / re-invited / knock accepted
- banned / kicked and banned
- knocking / re-knocking

Other memberships produce no message. Membership events from a state block produce no message (see State blocks add no timeline messages).

#### Scenario: Kick
- **WHEN** a `leave` has prev `join` and the sender differs from the target
- **THEN** the text is `Membership: <target> was removed from the room by <sender>`

#### Scenario: Display name change
- **WHEN** a `join` has prev `join` with displayname A and new displayname B
- **THEN** the text is `Membership: B changed display name from A to B`

### Requirement: Paginated history keeps current state
State events from a paginated history page (both `chunk` and `state` of `GET /rooms/<r>/messages`) SHALL NOT change the room's current state: `name`, `topic`, `avatar_url`, `tombstone`, `aliases`, `members` or `space_rooms`. Events in `chunk` SHALL still add their timeline state messages (room state text, canonical alias text, membership text); events in `state` SHALL add none. A display name from history SHALL never replace a newer one. Events from `/sync` and `GET /rooms/<r>/state` are applied as before.

#### Scenario: Older name in history
- **WHEN** a sync sets the room name to `New` and a history page then delivers an older `m.room.name` with name `Old`
- **THEN** the room name is still `New`

#### Scenario: Topic and avatar in history
- **WHEN** the room has topic `T2` and avatar `mxc://s/a2`, and a history page delivers older `m.room.topic` `T1` and `m.room.avatar` `mxc://s/a1`
- **THEN** the topic is still `T2` and the avatar is still `mxc://s/a2`

#### Scenario: Tombstone in history
- **WHEN** a room has no tombstone and a history page delivers an `m.room.tombstone`
- **THEN** the room still has no tombstone

#### Scenario: Space child in history
- **WHEN** a history page delivers an `m.space.child` with content for `!child:s`
- **THEN** `!child:s` is not added to `space_rooms`

#### Scenario: Older aliases in history
- **WHEN** the room has aliases `#new:s` and a history page delivers an older canonical alias event with alias `#old:s`
- **THEN** the aliases are still `#new:s`, and the state message `<sender> set the room aliases to #old:s` is in the timeline

#### Scenario: Alias in history does not name an unnamed room
- **WHEN** a room has no name and no aliases, and a history page delivers a canonical alias event with alias `#old:s`
- **THEN** the room name is still the room id

#### Scenario: Old leave in history
- **WHEN** `@bob:s` is a member and a history page delivers an older `leave` for `@bob:s`
- **THEN** `@bob:s` is still a member, and the `Membership: … left the room` message is in the timeline

#### Scenario: Old join in history
- **WHEN** `@carol:s` is not a member and a history page delivers an older `join` for `@carol:s`
- **THEN** `@carol:s` is still not a member, and the `Membership: … joined the room` message is in the timeline

#### Scenario: Older display name in history
- **WHEN** `@bob:s` has display name `Bob2` from a sync at ts 2000, and a history page delivers a `join` for `@bob:s` at ts 100 with displayname `Bob1`
- **THEN** the display name of `@bob:s` is still `Bob2`

#### Scenario: Fetched display name beats history
- **WHEN** the display name `Bob2` of `@bob:s` was learned from `joined_members` or `GET /profile`, and a history page then delivers a `join` for `@bob:s` at ts 100 with displayname `Bob1`
- **THEN** the display name of `@bob:s` is still `Bob2`

#### Scenario: Live member event replaces a fetched display name
- **WHEN** the display name `Bob Global` of `@bob:s` was learned from `GET /profile`, and a sync then delivers a `join` for `@bob:s` with displayname `Bob Room` and a server timestamp older than the fetch
- **THEN** the display name of `@bob:s` is `Bob Room`

#### Scenario: Sync still applies state
- **WHEN** a history page delivers `m.room.name` `Old`, and a sync then delivers `m.room.name` `New`
- **THEN** the room name is `New`
