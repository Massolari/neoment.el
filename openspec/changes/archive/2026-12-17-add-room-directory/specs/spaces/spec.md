# Spec Delta

## ADDED Requirements

### Requirement: Joined space item opens as a space
After joining an unjoined item of the space buffer whose `room_type` is `m.space`, the client SHALL open it in the space buffer, even when sync does not have the room's state yet. Any other joined item opens in its room buffer.

#### Scenario: Join a sub-space from space
- **WHEN** the user confirms Join on an unjoined sub-space and the join succeeds before sync knows the room
- **THEN** the space buffer of the sub-space opens, not a room buffer

#### Scenario: Join a room from space
- **WHEN** the user confirms Join on an unjoined room that is not a space
- **THEN** the room buffer of that room opens
