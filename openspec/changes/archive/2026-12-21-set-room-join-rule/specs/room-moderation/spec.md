# Spec Delta

## ADDED Requirements

### Requirement: Change the join rule
Changing who can join a joined room SHALL first check that the user may send `m.room.join_rules`, then fetch `GET /rooms/<r>/state/m.room.join_rules/`, and, from the command loop, read the rule with `completing-read` and the prompt `Who can join <room>: `, requiring a match. The candidates are `Public (anyone can join)`, `Invite only`, `Ask to join (knock)`, `Space members` and `Space members or ask to join`; the current rule's candidate SHALL be the default. When the current rule has no candidate, an empty answer SHALL send nothing and show `Who can join <room> is unchanged`. When the fetch fails with an error other than `404`, the command SHALL go on with the join rules known from sync; when they are unknown it SHALL show `Failed to fetch who can join <room>: <error>` and ask nothing.

#### Scenario: Prompt with the current rule as default
- **WHEN** the user may change the join rule of `Dev`, a version 10 room whose fetched join rule is `invite`, and runs the command
- **THEN** `Who can join Dev: ` is read with the five candidates and `Invite only` as the default

#### Scenario: No join rules event
- **WHEN** the fetch of the join rules of `Dev` answers `404`
- **THEN** the prompt is read with `Invite only` as the default

#### Scenario: Join rules fetch fails
- **WHEN** the join rules of `Dev` are unknown and their fetch fails with a network error
- **THEN** `Failed to fetch who can join Dev: <error>` is shown and nothing is asked

#### Scenario: Join rules fetch fails with known join rules
- **WHEN** sync gave `Dev` the join rule `public` and the fetch of its join rules fails with `500`
- **THEN** no error is shown and the prompt is read with `Public (anyone can join)` as the default

#### Scenario: Empty answer for an unoffered rule
- **WHEN** the join rule of `Dev` is `private` and the user gives an empty answer
- **THEN** `Who can join Dev is unchanged` is shown and nothing is sent

### Requirement: Join rules offered by room version
The candidates SHALL be only the rules the room version supports: `public` and `invite` always, `knock` from version 7, `restricted` from version 8 and `knock_restricted` from version 10. A room version that is not an integer SHALL offer every rule. When the room version is unknown, the client SHALL fetch `m.room.create` before prompting; if that fails, every rule is offered.

#### Scenario: Version 7 room
- **WHEN** the user changes the join rule of a version 7 room
- **THEN** the candidates are `Public (anyone can join)`, `Invite only` and `Ask to join (knock)`

#### Scenario: Version 6 room
- **WHEN** the user changes the join rule of a version 6 room
- **THEN** the candidates are `Public (anyone can join)` and `Invite only`

#### Scenario: Unknown room version
- **WHEN** the room version of `Dev` is unknown and the user changes its join rule
- **THEN** `m.room.create` is fetched, its `room_version` `8` is recorded, and the candidates stop at `Space members`

### Requirement: Spaces for restricted join rules
Choosing `Space members` or `Space members or ask to join` SHALL read the spaces with `completing-read-multiple` and the prompt `Spaces whose members can join: `. The candidates are the joined spaces other than the room, plus the spaces already allowed, each shown as `<name> (<room id>)`, the name trimmed and its commas replaced by spaces. The default is the spaces already allowed, else the room's parent space. An empty answer, or having no candidate, SHALL send nothing.

#### Scenario: Restrict to a space
- **WHEN** the user has joined the space `Team` (`!t:s`), which is the parent of `Dev`, and chooses `Space members`
- **THEN** `Spaces whose members can join: ` offers `Team (!t:s)` with it as the default

#### Scenario: No space to offer
- **WHEN** the user has joined no space, `Dev` allows none, and the user chooses `Space members`
- **THEN** `You are not in any space` is shown and nothing is sent

#### Scenario: No space chosen
- **WHEN** the user clears the default and answers the space prompt with nothing
- **THEN** `Choose at least one space` is shown and nothing is sent

### Requirement: Join rule request
The chosen rule SHALL be sent with `PUT /rooms/<r>/state/m.room.join_rules/` and the content `{"join_rule": <rule>}`, plus, for `restricted` and `knock_restricted`, `"allow"` with one `{"type": "m.room_membership", "room_id": <space>}` per chosen space. A choice equal to the current rule and spaces SHALL send nothing and show `Who can join <room> is unchanged`.

#### Scenario: Make a room invite only
- **WHEN** `Dev` (`!r:s`) is public and the user chooses `Invite only`
- **THEN** `PUT /rooms/!r:s/state/m.room.join_rules/` is sent with `{"join_rule":"invite"}`

#### Scenario: Restrict to two spaces
- **WHEN** the user chooses `Space members` and the spaces `!a:s` and `!b:s`
- **THEN** the content sent is `{"join_rule":"restricted","allow":[{"type":"m.room_membership","room_id":"!a:s"},{"type":"m.room_membership","room_id":"!b:s"}]}`

#### Scenario: Unchanged rule
- **WHEN** the join rule of `Dev` is `invite` and the user chooses `Invite only`
- **THEN** `Who can join Dev is unchanged` is shown and nothing is sent

### Requirement: Join rule request result
On success the room's join rules SHALL be updated at once, its room info buffer re-rendered, and `Changed who can join <room>: <access>` shown, `<access>` as in the room info buffer's `Access:` line. Errors SHALL follow Forbidden responses with the action `change who can join`, and leave the join rules unchanged.

#### Scenario: Success shown at once
- **WHEN** `Dev` is public, its room info buffer is open, and the change to `Invite only` succeeds
- **THEN** `Changed who can join Dev: Invite only` is shown and the buffer shows `Access: Invite only [J] change` before any sync

#### Scenario: Server refuses
- **WHEN** the request fails with `M_FORBIDDEN` and `Not allowed`
- **THEN** `Not allowed to change who can join in Dev: Not allowed` is shown as an error and the room's join rule is unchanged

### Requirement: Join rule permission refused before prompting
When the user may not send `m.room.join_rules` (its `events` level, else `state_default`), the command SHALL show `You need power level <n> to change who can join in <room>` and SHALL neither fetch nor prompt. With unknown power levels the command goes on. Outside a joined room it SHALL show `Only available in joined rooms`.

#### Scenario: Level too low
- **WHEN** `m.room.join_rules` requires level 50, the user has level 0 in `Dev` and runs the command
- **THEN** `You need power level 50 to change who can join in Dev` is shown and no request is sent

### Requirement: Offer to publish a room made public
When a request that made a room `public` succeeds and its previous rule was not `public`, the client SHALL ask, from the command loop, `Publish <room> in the room directory of <server>? `. Yes SHALL send `PUT /directory/list/room/<r>` with `{"visibility":"public"}` and show `Published <room> in the room directory`; no SHALL send nothing. Errors SHALL follow Forbidden responses with the action `publish the room in the room directory`.

#### Scenario: Publish after making public
- **WHEN** `Dev` (`!r:s`) on server `s` becomes public and the user answers yes
- **THEN** `PUT /directory/list/room/!r:s` is sent with `{"visibility":"public"}` and `Published Dev in the room directory` is shown

#### Scenario: Decline publishing
- **WHEN** `Dev` becomes public and the user answers no
- **THEN** no directory request is sent

#### Scenario: Rule other than public
- **WHEN** `Dev` is invite only and the user changes its join rule to `Ask to join (knock)`
- **THEN** no publishing question is asked

### Requirement: Join rules fetch
The client SHALL be able to fetch a joined room's join rules with `GET /rooms/<r>/state/m.room.join_rules/` and apply them like the sync event. A `404` SHALL record the rule `invite`; other errors leave the join rules as they were, silently. Join rules a live event set while the request was in flight SHALL NOT be replaced.

#### Scenario: Fetched join rules
- **WHEN** the join rules of `Dev` are unknown and the fetch answers `{"join_rule":"knock"}`
- **THEN** the room's join rule is `knock`

#### Scenario: Room without join rules event
- **WHEN** the fetch of the join rules of `Dev` answers `404`
- **THEN** the room's join rule is `invite`
