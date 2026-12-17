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

#### Scenario: Close the rooms list
- **WHEN** the user presses `q` in the rooms list
- **THEN** the rooms list window is closed

#### Scenario: Open the room directory
- **WHEN** the user presses `/` in the rooms list
- **THEN** the room directory opens next to the rooms list
