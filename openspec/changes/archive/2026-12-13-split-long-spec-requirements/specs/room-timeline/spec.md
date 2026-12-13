## ADDED Requirements

### Requirement: Room buffer naming
A room buffer SHALL be named `*neoment-room: <Space/Name>*`. The name SHALL NOT contain the room ID, except when the room's display name is not known yet (for example, a room opened right after joining, before the next sync); then `neoment-room-display-name` falls back to the room ID. When another buffer already has that name, Emacs' standard `<N>` suffix tells them apart.

#### Scenario: Room buffer name
- **WHEN** the user opens room `!r:s`, whose display name is `dev`, which is in no space
- **THEN** the buffer is named `*neoment-room: dev*`

#### Scenario: Two rooms with the same display name
- **WHEN** the user opens two different rooms that are both displayed as `dev`
- **THEN** the buffers are named `*neoment-room: dev*` and `*neoment-room: dev*<2>`, and each one shows its own room

### Requirement: Room buffer reuse and initial content
If the room's buffer already exists, opening the room again SHALL show and re-render it. The initial content of a new room buffer SHALL be `Loading...`.

#### Scenario: Reopen existing room
- **WHEN** the user opens a room whose buffer already exists
- **THEN** that buffer is displayed and no second buffer is created

#### Scenario: Initial content
- **WHEN** a room buffer is created before its first render
- **THEN** its text is exactly `Loading...`, starting at column 0 of the text area

## REMOVED Requirements

### Requirement: Room buffer identity
**Reason**: Its description exceeded the 500-character limit of strict validation; it is split into requirements that each state one behavior, with no change in behavior.
**Migration**: See the ADDED requirements "Room buffer naming", "Room buffer reuse and initial content", which hold its text and all of its scenarios.
