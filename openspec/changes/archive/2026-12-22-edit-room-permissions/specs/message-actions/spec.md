# Spec Delta

## MODIFIED Requirements

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level and `X` unban, and a *Room settings* group with `E` set the room name, `T` set the room topic, `c` set the room avatar from a file, `C` set it from the clipboard image, `D` remove it, `J` change who can join, `H` set the history visibility, `G` set the guest access, `S` change a permission, `!` toggle read-only and `#` open the addresses menu.

#### Scenario: Unban from the menu
- **WHEN** the user presses `M X` in a room where they may ban and kick
- **THEN** the unban prompt opens

#### Scenario: Set the avatar from the menu
- **WHEN** the user presses `M c` in a room where they may send `m.room.avatar`
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Change the join rule from the menu
- **WHEN** the user presses `M J` in a room where they may send `m.room.join_rules`
- **THEN** `Who can join <room>: ` is read with `completing-read`

#### Scenario: Set the history visibility from the menu
- **WHEN** the user presses `M H` in a room where they may send `m.room.history_visibility`
- **THEN** the history visibility prompt opens

#### Scenario: Set the guest access from the menu
- **WHEN** the user presses `M G` in a room where they may send `m.room.guest_access`
- **THEN** the guest access prompt opens

#### Scenario: Change a permission from the menu
- **WHEN** the user presses `M S` in a room where they may send `m.room.power_levels`
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: Toggle read-only from the menu
- **WHEN** the user presses `M !` in a room where they may send `m.room.power_levels`
- **THEN** the read-only toggle runs on the room of the room buffer

### Requirement: Inapt entries in the room command menu
An entry of the *Moderation* or *Room settings* group of the room command menu that the user's power level does not allow (see `room-permissions`, ignoring the target) SHALL be shown as inapt and cannot be picked; with unknown power levels every entry is available.

#### Scenario: Regular member's menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M`
- **THEN** the kick, ban, unban, set power level, room name, room topic, the three avatar entries, the join rule entry, the history visibility entry, the guest access entry, the permission entry and the read-only entry are inapt and the invite entry is available
