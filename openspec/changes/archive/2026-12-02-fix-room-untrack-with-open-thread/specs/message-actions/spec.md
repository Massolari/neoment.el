# Spec Delta

## MODIFIED Requirements

### Requirement: Room info and quit
`i` SHALL open or focus room info in a window to the right, 50 columns wide. `q` SHALL kill the room buffer. `P` SHALL load more history.

#### Scenario: Quit
- **WHEN** the user presses `q` in a room buffer and no thread buffer of that room is open
- **THEN** the room buffer is killed and the room is untracked

#### Scenario: Quit with a thread buffer open
- **WHEN** the user presses `q` in a room buffer while a thread buffer of that room is open
- **THEN** the room buffer is killed, the room stays tracked, and the room list no longer shows the room under Buffers
