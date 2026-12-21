# Spec Delta

## MODIFIED Requirements

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level and `X` unban, and a *Room settings* group with `E` set the room name, `T` set the room topic, `c` set the room avatar from a file, `C` set it from the clipboard image, `D` remove it and `H` set the history visibility. An entry the user's power level does not allow (see `room-permissions`, ignoring the target) SHALL be shown as inapt and cannot be picked; with unknown power levels every entry is available.

#### Scenario: Unban from the menu
- **WHEN** the user presses `M X` in a room where they may ban and kick
- **THEN** the unban prompt opens

#### Scenario: Regular member's menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M`
- **THEN** the kick, ban, unban, set power level, room name, room topic, the three avatar entries and the history visibility entry are inapt and the invite entry is available

#### Scenario: Set the avatar from the menu
- **WHEN** the user presses `M c` in a room where they may send `m.room.avatar`
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Set the history visibility from the menu
- **WHEN** the user presses `M H` in a room where they may send `m.room.history_visibility`
- **THEN** the history visibility prompt opens
