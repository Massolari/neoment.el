# Spec Delta

## ADDED Requirements

### Requirement: Call marker in the header line
While the room has an active call (see matrix-events "Call member state"), the header line of its room and thread buffers SHALL show ` [call in progress]` right after the room name. In a room buffer it comes before ` - <topic>`. In a thread buffer it comes after `🧵 Thread in <name>`. When no call is active, the header line is as "Room buffer display" describes.

#### Scenario: Header with an active call
- **WHEN** the room "dev" has topic "Daily chat" and an active call
- **THEN** the header line shows `dev [call in progress] - Daily chat`

#### Scenario: Header without a topic
- **WHEN** the room "dev" has no topic and an active call
- **THEN** the header line shows `dev [call in progress]`

#### Scenario: Thread header with an active call
- **WHEN** a thread buffer of the room "dev" is shown while the room has an active call
- **THEN** the header line shows `🧵 Thread in dev [call in progress]`

#### Scenario: Call ends
- **WHEN** the only call member of "dev" leaves
- **THEN** the header line shows `dev - Daily chat` again
