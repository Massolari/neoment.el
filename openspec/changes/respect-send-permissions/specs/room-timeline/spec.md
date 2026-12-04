# Spec Delta

## ADDED Requirements

### Requirement: Read-only notice
When the user cannot send `m.room.message` in a room that is not tombstoned, its room and thread buffers SHALL show an empty line and then `You do not have permission to post to this room` in the comment face, after the messages and before any typing line. The lines SHALL start at column 0 of the text area. The notice SHALL appear or disappear on the next render after the power levels change.

#### Scenario: Read-only room
- **WHEN** a room's power levels require 50 for `m.room.message` and the user's level is 0
- **THEN** the room buffer ends with an empty line and `You do not have permission to post to this room`, starting at column 0 of the text area

#### Scenario: Read-only thread buffer
- **WHEN** the room is read-only for the user and a thread buffer of it is rendered
- **THEN** the thread buffer ends with an empty line and `You do not have permission to post to this room`

#### Scenario: Read-only room with typing users
- **WHEN** the room is read-only for the user and Alice is typing
- **THEN** the notice is followed by the last line `Typing: Alice`

#### Scenario: Permission granted
- **WHEN** the room is read-only for the user and an `m.room.power_levels` event raises the user's level to 50
- **THEN** the re-rendered buffer has no read-only notice

#### Scenario: Tombstoned room
- **WHEN** a tombstoned room is read-only for the user
- **THEN** the buffer shows the tombstone lines and not the read-only notice

#### Scenario: Room that allows posting
- **WHEN** the user can send `m.room.message` in the room
- **THEN** no read-only notice is shown
