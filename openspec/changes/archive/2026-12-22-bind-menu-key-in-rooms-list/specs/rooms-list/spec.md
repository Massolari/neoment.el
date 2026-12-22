# Spec Delta

## ADDED Requirements

### Requirement: Rooms list command menu key
In `neoment-rooms-mode`, `M` SHALL open the Neoment command menu (`neoment-menu`) on any line, whatever room is at point. The key SHALL be bound in the room list keymap itself, so that `?` (`describe-mode`) lists it.

#### Scenario: Open the command menu from the rooms list
- **WHEN** the user presses `M` in the rooms list, with point on any line
- **THEN** the Neoment command menu opens, whatever room is on the line, and its keys (for example `L` "Log out" or `j` "Join room, alias or user") can be pressed next

#### Scenario: Key shown in the mode help
- **WHEN** the user presses `?` in the rooms list
- **THEN** the help lists `M` bound to `neoment-menu`
