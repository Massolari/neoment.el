# Spec Delta

## MODIFIED Requirements

### Requirement: Permissions section
The room info buffer of a joined room SHALL show, between the Links section and the members header, `── Permissions ──`, a hint line `[RET] change [S] change a permission [!] toggle read-only`, the own level line, then one line `<permission>: <level label>` per permission, in the order of the room permissions list. With unknown power levels the section SHALL show `Permissions unknown` instead of these lines.

#### Scenario: Default power levels
- **WHEN** a joined room has power levels `{users_default: 0, events_default: 0}`
- **THEN** the section lists `Send messages: Default (0)`, `Kick users: Moderator (50)` and `Notify everyone (@room): Moderator (50)`

#### Scenario: Read-only room
- **WHEN** the room's power levels have `events_default` 50 and no `m.room.message` entry
- **THEN** the section lists `Send messages: Moderator (50)`

#### Scenario: Unknown power levels
- **WHEN** the room's power levels are unknown
- **THEN** the section shows `Permissions unknown`, and no `Your level:` line

#### Scenario: Permissions of an invite
- **WHEN** the room is an invite
- **THEN** no Permissions section is shown

## ADDED Requirements

### Requirement: Own level line
The own level line SHALL read `Your level: <label>`, where the label is the user's own power level in the room in the format of the permission lines, or `Creator` for a creator of the room (room version 12 or later). It SHALL NOT be a permission line: `RET` and `S` on it SHALL act as off a permission line. It SHALL follow changes of the power levels and of the creators.

#### Scenario: Moderator
- **WHEN** the user has level 50 in the joined room `Dev`
- **THEN** the line right under the Permissions hint line reads `Your level: Moderator (50)`

#### Scenario: Default level
- **WHEN** the room's power levels are `{users_default: 0}` and do not list the user
- **THEN** the line reads `Your level: Default (0)`

#### Scenario: Custom level
- **WHEN** the user has level 75 and `users_default` is 0
- **THEN** the line reads `Your level: Custom (75)`

#### Scenario: Creator
- **WHEN** the user is a recorded creator of a room of version 12
- **THEN** the line reads `Your level: Creator`

#### Scenario: S on the own level line
- **WHEN** the user presses `S` on the `Your level:` line
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: RET on the own level line
- **WHEN** the user presses `RET` on the `Your level:` line
- **THEN** no permission level prompt opens and `No member on this line` is shown

#### Scenario: Level changed
- **WHEN** the room info buffer is open and the user's level changes from 0 to 50
- **THEN** after the re-render the line reads `Your level: Moderator (50)`
