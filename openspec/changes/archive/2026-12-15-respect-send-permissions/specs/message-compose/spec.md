# Spec Delta

## MODIFIED Requirements

### Requirement: Send and cancel keys
`C-c C-c` SHALL send and `C-c C-k` SHALL cancel. Sending joins lines with `\n`, does nothing if the text is empty and there is no attachment, and otherwise sends and closes. Errors show `Error sending message: <e>`. When the user cannot send `m.room.message` in the compose buffer's room, `C-c C-c` SHALL show `You do not have permission to post to this room`, send nothing, and keep the buffer open with its text.

#### Scenario: Empty send
- **WHEN** the buffer is empty and there is no attachment
- **THEN** nothing is sent and the buffer stays open

#### Scenario: Permission lost while composing
- **WHEN** the user wrote `hello` in a compose buffer, the room's power levels then changed so they cannot send `m.room.message`, and they press `C-c C-c`
- **THEN** `You do not have permission to post to this room` is shown, nothing is sent, and the compose buffer stays open containing `hello`
