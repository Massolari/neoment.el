## MODIFIED Requirements

### Requirement: Leave room
`neoment-room-leave` SHALL ask `Are you sure you want to leave the room <name>?` (default No). On success it SHALL show `Left room <name>`, kill every live room and thread buffer of the room (not only the buffer the command was run from) and refresh the room list. A "Not a known room" error SHALL remove the room locally, show `Removed room <name> from list` and kill every live room and thread buffer of the room. `M_FORBIDDEN` SHALL count as success.

#### Scenario: Server already removed user
- **WHEN** the leave request fails with `M_FORBIDDEN`
- **THEN** it is treated as a successful leave

#### Scenario: Leaving from the main buffer closes its threads
- **WHEN** the room buffer and one of its thread buffers are open and the user leaves the room from the room buffer
- **THEN** both the room buffer and the thread buffer are killed

#### Scenario: Leaving from a thread buffer closes the main buffer
- **WHEN** the room buffer and one of its thread buffers are open and the user leaves the room from the thread buffer
- **THEN** both the thread buffer and the room buffer are killed

#### Scenario: Unknown room closes all its buffers
- **WHEN** the leave request fails with "Not a known room" while the room buffer and a thread buffer are open
- **THEN** the room is removed locally and both buffers are killed

#### Scenario: Other rooms are untouched
- **WHEN** the user leaves a room while a buffer of a different room is open
- **THEN** the other room's buffer stays live
