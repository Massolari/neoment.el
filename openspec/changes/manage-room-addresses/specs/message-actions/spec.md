# Spec Delta

## MODIFIED Requirements

### Requirement: Moderation groups in the room command menu
The room command menu SHALL have a *Moderation* group with `I` invite, `K` kick, `B` ban, `+` set power level and `X` unban, and a *Room settings* group with `E` set the room name, `T` set the room topic, `c` set the room avatar from a file, `C` set it from the clipboard image, `D` remove it, `J` change who can join, `H` set the history visibility and `#` open the addresses menu.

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

## ADDED Requirements

### Requirement: Addresses menu from the room command menu
The *Room settings* group of the room command menu SHALL have `#` `Addresses`, opening a menu with `a` add an address, `D` remove an address, `m` set the main address, `p` set the alternative addresses and `v` toggle the room directory, each acting on the room of the room buffer (see `room-moderation`).

#### Scenario: Add an address from the menu
- **WHEN** the user presses `M # a` in a joined room
- **THEN** `New address: #` is read

#### Scenario: Toggle the directory from the menu
- **WHEN** the user presses `M # v` in a joined room
- **THEN** the room's directory visibility is fetched and the publish or remove question is asked

### Requirement: Inapt entries in the addresses menu
In the addresses menu, `m` and `p` SHALL be inapt when the user's power level does not allow sending `m.room.canonical_alias`; with unknown power levels they are available. `a`, `D` and `v` SHALL always be available, since the server decides.

#### Scenario: Regular member's addresses menu
- **WHEN** the user has level 0 in a room with default power levels and presses `M #`
- **THEN** `m` and `p` are inapt and `a`, `D` and `v` are available
