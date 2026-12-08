# Spec Delta

## ADDED Requirements

### Requirement: Space commands outside a space buffer
The commands that reload the space, add a room to the space, remove a room from its parent space, toggle whether a room is suggested, or quit the space buffer SHALL stay available by name (`M-x`). Run outside a space buffer, each SHALL signal a user error `Not in a space buffer`, send no request, and leave every buffer as it was. A line of a space buffer yanked into another buffer SHALL NOT count as a space buffer. Inside a space buffer they behave as before.

#### Scenario: Reload outside a space buffer
- **WHEN** the user runs `M-x neoment-space-reload` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no hierarchy request is sent

#### Scenario: Add room outside a space buffer
- **WHEN** the user runs `M-x neoment-space-add-room` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no room picker is shown and no state event is sent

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
