# Spec Delta

## ADDED Requirements

### Requirement: Superseded rooms are hidden
A joined room is superseded when its tombstone names a replacement room and the user is a member of that room. While `neoment-rooms-show-superseded-rooms` is nil (the default), the room list SHALL leave superseded rooms out of every section except Buffers and out of the Spaces tree, and section counts SHALL count only the rooms shown. Other tombstoned rooms SHALL stay in the list.

#### Scenario: Replacement joined
- **GIVEN** `!old:s` is tombstoned with replacement `!new:s`, and the user is a member of both
- **WHEN** the room list renders
- **THEN** `!new:s` is listed, `!old:s` is not, and the Rooms header reads `Rooms (1)` when they are its only rooms

#### Scenario: Replacement not joined
- **GIVEN** `!old:s` is tombstoned with replacement `!new:s`, and the user is not a member of `!new:s`
- **WHEN** the room list renders
- **THEN** `!old:s` is listed in its usual section

#### Scenario: Tombstone without replacement
- **GIVEN** `!old:s` is tombstoned and its tombstone names no replacement room
- **WHEN** the room list renders
- **THEN** `!old:s` is listed in its usual section

#### Scenario: Replacement joined later
- **GIVEN** `!old:s` is listed because the user is not a member of its replacement `!new:s`
- **WHEN** a sync reports that the user joined `!new:s`
- **THEN** the re-rendered list shows `!new:s` and no longer shows `!old:s`

#### Scenario: Superseded room in another section
- **GIVEN** `!old:s` is a favourite, tombstoned with replacement `!new:s`, and the user is a member of `!new:s`
- **WHEN** the room list renders
- **THEN** `!old:s` is not under Favorites and the Favorites count leaves it out

#### Scenario: Superseded space child
- **GIVEN** the expanded space `Top` lists `!old:s` and `!new:s` as children, `!old:s` is tombstoned with replacement `!new:s`, and the user is a member of both
- **WHEN** the room list renders
- **THEN** only `!new:s` is shown below `Top`

#### Scenario: Superseded room open in a buffer
- **GIVEN** `!old:s` is superseded by the joined `!new:s` and `!old:s` is open in a room buffer
- **WHEN** the room list renders
- **THEN** `!old:s` is listed under Buffers

#### Scenario: Unread superseded room
- **GIVEN** `!old:s` is superseded by the joined `!new:s` and has unread highlights
- **WHEN** the room list renders
- **THEN** no line of the list shows `!old:s` or its unread badge

### Requirement: Toggle superseded rooms
In `neoment-rooms-mode`, `U` SHALL run `neoment-rooms-toggle-superseded` on any line. It SHALL flip `neoment-rooms-show-superseded-rooms` for the session, show `Superseded rooms shown` or `Superseded rooms hidden`, and re-render the list. While the option is non-nil, superseded rooms SHALL be listed as any other room.

#### Scenario: Show superseded rooms
- **GIVEN** `!old:s` is superseded by the joined `!new:s` and superseded rooms are hidden
- **WHEN** the user presses `U` in the room list, on any line
- **THEN** `Superseded rooms shown` is shown and both `!old:s` and `!new:s` are listed in their usual sections

#### Scenario: Hide them again
- **GIVEN** superseded rooms are shown
- **WHEN** the user presses `U` in the room list
- **THEN** `Superseded rooms hidden` is shown and superseded rooms are left out again

#### Scenario: Point on a room that gets hidden
- **GIVEN** superseded rooms are shown and point is on the `!old:s` line
- **WHEN** the user presses `U`
- **THEN** `!old:s` is no longer listed and point stays on the same line number, as for any room that leaves the list

#### Scenario: Hidden room stays reachable
- **GIVEN** superseded rooms are hidden and `!old:s` is superseded
- **WHEN** the user runs `neoment-pick-room`
- **THEN** `!old:s` is among the candidates

### Requirement: Section visibility and headers
Favorites, People, Rooms and Low priority SHALL always be shown. Invited, Buffers and Spaces SHALL only appear when not empty. Headers read `<arrow> <icon>  <Name> (<n>)`, and an empty line separates sections.

#### Scenario: Empty sections
- **WHEN** no room is open in a buffer and the user has no rooms at all
- **THEN** the Favorites, People, Rooms and Low priority headers are rendered with `(0)` and no Buffers header is rendered

## MODIFIED Requirements

### Requirement: Spaces tree
The Spaces section SHALL show each space as `<indent><arrow> <name>`, folded by default. Its children are the rooms the user belongs to, nested recursively one indent level deeper, except superseded rooms while they are hidden (see "Superseded rooms are hidden"). Fold state is keyed by space id.

#### Scenario: Expand space
- **WHEN** the user presses TAB on a folded space line
- **THEN** its joined child rooms and sub-spaces appear indented below it

### Requirement: Sections and classification
Each room SHALL appear in exactly one section, chosen by this priority:
1. open in a buffer → Buffers
2. favourite → Favorites
3. DM → People
4. low priority → Low priority
5. a space that is not a child of another space → Spaces
6. otherwise → Rooms

Invited rooms go to Invited. Exception: while hidden (see "Superseded rooms are hidden"), a superseded room SHALL appear in no section unless it is open, then under Buffers.

#### Scenario: Favourite DM open in buffer
- **WHEN** a favourite DM room is open in a buffer
- **THEN** it appears only under Buffers

#### Scenario: No invites
- **WHEN** there are no invited rooms
- **THEN** no Invited section is rendered

#### Scenario: Hidden superseded room
- **GIVEN** `!old:s` is superseded by the joined `!new:s`, superseded rooms are hidden, and `!old:s` is not open in a buffer
- **WHEN** the room list renders
- **THEN** `!old:s` appears in no section
