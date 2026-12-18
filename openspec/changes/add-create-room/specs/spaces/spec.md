# Spec Delta

## ADDED Requirements

### Requirement: Create a room from the space buffer
`c r` in the space buffer SHALL create a room as a child of the buffer's space (see room-creation, "Create a room in a space"), whatever line point is on. `c` SHALL be a prefix key for creation commands in the space buffer.

#### Scenario: Create in the space
- **WHEN** the user presses `c r` in the space buffer of `!sp:s`, with point on the line of a child room
- **THEN** the room is created as a child of `!sp:s`, not of the child room on that line

#### Scenario: No permission from the key
- **WHEN** the user presses `c r` and may not manage the children of the buffer's space
- **THEN** `You do not have permission to manage rooms in this space` is shown and no prompt is shown

## MODIFIED Requirements

### Requirement: Space commands outside a space buffer
The space buffer commands (reload, add a room, create a room, remove a room, toggle suggested, create a subspace, quit) SHALL stay available by name (`M-x`). Run outside a space buffer, each SHALL signal the user error `Not in a space buffer`, send no request and change no buffer. A yanked space buffer line SHALL NOT count as a space buffer. Inside a space buffer they behave as before.

#### Scenario: Reload outside a space buffer
- **WHEN** the user runs `M-x neoment-space-reload` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no hierarchy request is sent

#### Scenario: Add room outside a space buffer
- **WHEN** the user runs `M-x neoment-space-add-room` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no room picker is shown and no state event is sent

#### Scenario: Create room outside a space buffer
- **WHEN** the user runs `M-x neoment-space-create-room` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no prompt is shown and no request is sent

#### Scenario: Create subspace outside a space buffer
- **WHEN** the user runs `M-x neoment-space-create-subspace` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no prompt is shown and no request is sent

#### Scenario: Quit outside a space buffer
- **WHEN** the user runs `M-x neoment-space-quit` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** the current buffer is not killed

#### Scenario: Remove room on a yanked space line
- **GIVEN** a line of the space buffer, with its room item, yanked into a buffer that is not a space buffer
- **WHEN** the user runs `M-x neoment-space-remove-room` on that line
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no confirmation is asked and no state event is sent

#### Scenario: Toggle suggested on a yanked space line
- **GIVEN** a line of the space buffer, with its room item, yanked into a buffer that is not a space buffer
- **WHEN** the user runs `M-x neoment-space-toggle-suggested` on that line
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no state event is sent

#### Scenario: Reload inside a space buffer
- **WHEN** the user presses `g` or runs `M-x neoment-space-reload` in the buffer of space `!sp:s`
- **THEN** `GET /_matrix/client/v1/rooms/!sp:s/hierarchy` is sent, as before
