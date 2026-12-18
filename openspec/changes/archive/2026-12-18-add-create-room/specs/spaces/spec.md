# Spec Delta

## ADDED Requirements

### Requirement: Create a room from the space buffer
`c r` in the space buffer SHALL create a room as a child of the buffer's space (see room-creation, "Create a room in a space"), whatever line point is on. `c` SHALL be a prefix key for creation commands in the space buffer; `c s` creates a subspace, like `C` (see "Create a subspace").

#### Scenario: Create in the space
- **WHEN** the user presses `c r` in the space buffer of `!sp:s`, with point on the line of a child room
- **THEN** the room is created as a child of `!sp:s`, not of the child room on that line

#### Scenario: No permission from the key
- **WHEN** the user presses `c r` and may not manage the children of the buffer's space
- **THEN** `You do not have permission to manage rooms in this space` is shown and no prompt is shown

#### Scenario: Previewed space from the key
- **WHEN** the user presses `c r` in the buffer of `!abc:s`, an unjoined space that is not known locally
- **THEN** `Join this space to create a room in it` is shown, no prompt is shown and no request is sent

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

### Requirement: Create a space
`neoment-create-space`, also `C` or `c s` in the room list and the `neoment-command` subcommand `create_space`, SHALL create a new space from minibuffer answers (see "Space creation prompts"). Without an active session it SHALL show `Not logged in` and ask nothing. Before the request it SHALL show `Creating space <name>...`.

#### Scenario: Create while logged out
- **WHEN** the user runs `neoment-create-space` without a session
- **THEN** `Not logged in` is shown, no prompt is shown and no request is sent

#### Scenario: Create from the room list
- **WHEN** the user presses `C` or `c s` in the room list
- **THEN** `neoment-create-space` runs and asks `Space name: `

#### Scenario: Create from neoment-command
- **WHEN** the user picks `create_space` in `neoment-command`
- **THEN** `neoment-create-space` runs

### Requirement: Create a subspace
`C` or `c s` in a space buffer SHALL create a subspace of the buffer's space with the same prompts, checks and request as "Create a space", plus the `s` (space members) choice. Before any prompt it SHALL refuse with `Join this space to create a subspace in it` when the user is not a member of the space (see "Subspace membership"), and with `You do not have permission to manage rooms in this space` when the user may not manage its children (see "Space management permission").

#### Scenario: Not a member
- **WHEN** the user presses `C` in the buffer of space `!sp:s`, which the user has not joined
- **THEN** `Join this space to create a subspace in it` is shown, no prompt is shown and no request is sent

#### Scenario: No permission
- **WHEN** the user presses `C` in the buffer of `!sp:s` and may not manage its children
- **THEN** `You do not have permission to manage rooms in this space` is shown, no prompt is shown and no request is sent

#### Scenario: Create a subspace with the creation prefix
- **WHEN** the user presses `c s` in the buffer of `!sp:s`, a space the user has joined and may manage
- **THEN** the space creation prompts start, as with `C`, and the subspace is created in `!sp:s`

### Requirement: Space creation result
On success the client SHALL show `Created space <name>` and open the new space's buffer next to the room list. On failure it SHALL show `Error creating space: <e>`, `<e>` being the server's message, and open no buffer. An answer without a room id is a failure (see room-creation, "Create room request"): `<e>` is `No room id in the answer` and the space is not recorded as created in this session.

#### Scenario: Space created
- **WHEN** the server answers the creation with `{"room_id":"!new:s"}`
- **THEN** `Created space Emacs` is shown and the space buffer of `!new:s` opens and fetches its hierarchy

#### Scenario: Alias taken
- **WHEN** the server answers `400` with `M_ROOM_IN_USE` and error `Room alias already taken`
- **THEN** `Error creating space: Room alias already taken` is shown and no space buffer opens

#### Scenario: Space answer without a room id
- **WHEN** the server answers the creation of the space `Emacs` with a body that has no `room_id`
- **THEN** `Error creating space: No room id in the answer` is shown, no buffer opens and the space is not recorded as created in this session
