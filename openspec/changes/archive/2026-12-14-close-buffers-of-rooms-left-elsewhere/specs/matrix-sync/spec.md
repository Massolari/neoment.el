# Spec Delta

## MODIFIED Requirements

### Requirement: Left rooms
`rooms.leave` SHALL apply only to known (joined or invited) rooms and remove them from the list. Unknown rooms MUST NOT be created. When a known room is removed, every live room and thread buffer of that room SHALL be killed, in the initial sync too; buffers of other rooms SHALL stay live. Outside the initial sync, if another user sent the user's last `leave`/`ban` membership event, the client SHALL show the acknowledgement dialog `Room: <name>\n\n<membership text>\n\nPress OK to acknowledge.`

#### Scenario: Kicked by another user
- **WHEN** a non-initial sync reports the user left because `@mod` sent a `leave`
- **THEN** the room is removed and the dialog shows `Membership: <user> was removed from the room by <mod>`

#### Scenario: Self-leave
- **WHEN** the user's own leave arrives in `rooms.leave`
- **THEN** the room is removed and no dialog is shown

#### Scenario: Unknown room
- **WHEN** `rooms.leave` contains a room the client never knew
- **THEN** no room is created

#### Scenario: Removed room closes its buffers
- **WHEN** a sync reports a known room in `rooms.leave` while its room buffer and one of its thread buffers are open
- **THEN** both buffers are killed

#### Scenario: Kicked or banned room closes its buffers before the dialog
- **WHEN** a non-initial sync reports the user was kicked or banned by another user while the room buffer is open
- **THEN** the room buffer is killed and the acknowledgement dialog is still shown

#### Scenario: Self-leave from another client closes its buffers
- **WHEN** the user's own leave, sent from another client, arrives in `rooms.leave` while the room buffer is open
- **THEN** the room buffer is killed and no dialog is shown

#### Scenario: Initial sync closes the buffers of a left room
- **WHEN** the initial sync reports a known room in `rooms.leave` while its room buffer is open
- **THEN** the room buffer is killed and no dialog is shown

#### Scenario: Other rooms keep their buffers
- **WHEN** a sync removes one room while a buffer of a different room is open
- **THEN** the other room's buffer stays live

#### Scenario: A failing removal hook does not stop the removal
- **WHEN** a function on `neoment-client-room-removed-functions` signals an error while sync removes a room the user was kicked from
- **THEN** the room is still removed, its buffers are still killed, the acknowledgement dialog is still shown and the error is reported with a message
