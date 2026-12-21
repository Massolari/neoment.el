# Spec Delta

## MODIFIED Requirements

### Requirement: Rooms list general keys
In `neoment-rooms-mode`, these keys SHALL be bound:
- `q` closes the window
- `f`/`F` open the pickers
- `n`/`p` move to the next/previous room, space or section line, skipping preview lines
- `M-n` opens the global notification settings
- `s` changes presence
- `/` opens the room directory
- `C` creates a space
- `c r` creates a room (see room-creation) and `c s` creates a space, like `C`; `c` is a prefix key for creation commands

#### Scenario: Close the rooms list
- **WHEN** the user presses `q` in the rooms list
- **THEN** the rooms list window is closed

#### Scenario: Open the room directory
- **WHEN** the user presses `/` in the rooms list
- **THEN** the room directory opens next to the rooms list

#### Scenario: Create a space from the rooms list
- **WHEN** the user presses `C` in the rooms list, on any line
- **THEN** the space creation prompts start, whatever room is on the line

#### Scenario: Create a room from the rooms list
- **WHEN** the user presses `c r` in the rooms list, with point on any line
- **THEN** the create room command starts with the prompt `Room name: `, and the room it creates is not a child of any space

#### Scenario: Create a space with the creation prefix
- **WHEN** the user presses `c s` in the rooms list, on any line
- **THEN** the space creation prompts start, as with `C`
