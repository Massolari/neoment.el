## ADDED Requirements

### Requirement: Create a space
`neoment-create-space`, also `C` in the room list and the `neoment-command` subcommand `create_space`, SHALL create a new space from minibuffer answers (see "Space creation prompts"). Without an active session it SHALL show `Not logged in` and ask nothing. Before the request it SHALL show `Creating space <name>...`.

#### Scenario: Create while logged out
- **WHEN** the user runs `neoment-create-space` without a session
- **THEN** `Not logged in` is shown, no prompt is shown and no request is sent

#### Scenario: Create from the room list
- **WHEN** the user presses `C` in the room list
- **THEN** `neoment-create-space` runs and asks `Space name: `

#### Scenario: Create from neoment-command
- **WHEN** the user picks `create_space` in `neoment-command`
- **THEN** `neoment-create-space` runs

### Requirement: Space creation prompts
Creating a space SHALL ask, in order: `Space name: `, `Space topic (empty to skip): `, and `Space visibility:` with the choices `i` (invite only) and `p` (public). For public only, it SHALL then ask `Space address (e.g. my-space): `. Quitting any prompt SHALL send no request.

#### Scenario: Private space prompts
- **WHEN** the user answers `Emacs`, an empty topic, and `i`
- **THEN** no address is asked and the space is created as private

#### Scenario: Public space prompts
- **WHEN** the user answers `Emacs`, `All about Emacs`, `p`, and `emacs-br`
- **THEN** the space is created as public with the address localpart `emacs-br`

#### Scenario: Prompt quit
- **WHEN** the user presses `C-g` at the visibility prompt
- **THEN** no request is sent

### Requirement: Space creation input checks
A name that is empty or only whitespace SHALL show `The space name cannot be empty` and send no request. The name and topic are sent trimmed. An address that is empty after trimming, or contains `#`, `:` or whitespace, SHALL show `The space address must be a name like my-space, without # or :server` and send no request.

#### Scenario: Empty name
- **WHEN** the user answers `   ` to `Space name: `
- **THEN** `The space name cannot be empty` is shown, no further prompt is shown and no request is sent

#### Scenario: Full alias given as address
- **WHEN** the user answers `#emacs:s` to `Space address (e.g. my-space): `
- **THEN** `The space address must be a name like my-space, without # or :server` is shown and no request is sent

### Requirement: Space creation request
The client SHALL send `POST /_matrix/client/v3/createRoom` with `name`, `topic` only when non-empty, `creation_content` `{"type":"m.space"}`, and `power_level_content_override` `{"events_default":100}`. A private space SHALL have `preset` `private_chat` and `visibility` `private`. A public space SHALL have `preset` `public_chat`, `visibility` `public` and `room_alias_name` set to the address.

#### Scenario: Private space body
- **WHEN** the user creates the private space `Emacs` without topic
- **THEN** the body has `name` `Emacs`, `preset` `private_chat`, `visibility` `private`, `creation_content.type` `m.space` and `power_level_content_override.events_default` 100, and has no `topic` and no `room_alias_name`

#### Scenario: Public space body
- **WHEN** the user creates the public space `Emacs`, topic `All about Emacs`, address `emacs-br`
- **THEN** the body has `topic` `All about Emacs`, `preset` `public_chat`, `visibility` `public` and `room_alias_name` `emacs-br`

### Requirement: Space creation result
On success the client SHALL show `Created space <name>` and open the new space's buffer next to the room list. On failure it SHALL show `Error creating space: <e>`, `<e>` being the server's message, and open no buffer.

#### Scenario: Space created
- **WHEN** the server answers the creation with `{"room_id":"!new:s"}`
- **THEN** `Created space Emacs` is shown and the space buffer of `!new:s` opens and fetches its hierarchy

#### Scenario: Alias taken
- **WHEN** the server answers `400` with `M_ROOM_IN_USE` and error `Room alias already taken`
- **THEN** `Error creating space: Room alias already taken` is shown and no space buffer opens

### Requirement: Create a subspace
`C` in a space buffer SHALL create a subspace of the buffer's space with the same prompts, checks and request as "Create a space". Before any prompt it SHALL refuse with `Join this space to create a subspace in it` when the user is not a member of the space (see "Subspace membership"), and with `You do not have permission to manage rooms in this space` when the user may not manage its children (see "Space management permission").

#### Scenario: Not a member
- **WHEN** the user presses `C` in the buffer of space `!sp:s`, which the user has not joined
- **THEN** `Join this space to create a subspace in it` is shown, no prompt is shown and no request is sent

#### Scenario: No permission
- **WHEN** the user presses `C` in the buffer of `!sp:s` and may not manage its children
- **THEN** `You do not have permission to manage rooms in this space` is shown, no prompt is shown and no request is sent

### Requirement: Subspace membership
For "Create a subspace", a space the same user created in this session SHALL count as joined while sync has not delivered it yet. Any other space not known locally, such as an unjoined space previewed in a space buffer, SHALL NOT count as joined.

#### Scenario: Previewed space
- **WHEN** the user presses `C` in the buffer of `!abc:s`, an unjoined space that is not known locally
- **THEN** `Join this space to create a subspace in it` is shown, no prompt is shown and no request is sent

#### Scenario: Space just created
- **WHEN** the user creates the space `!new:s` and presses `C` in its space buffer before sync delivers it
- **THEN** the creation prompts start and the subspace is created in `!new:s`

### Requirement: Subspace parent link
The creation request of a subspace SHALL carry, in `initial_state`, the state event `m.space.parent` with state key the parent space id and content `{"via":[<user's server>],"canonical":true}`.

#### Scenario: Parent in initial state
- **WHEN** the user, on server `s`, creates a subspace in the buffer of `!sp:s`
- **THEN** the body's `initial_state` holds `{"type":"m.space.parent","state_key":"!sp:s","content":{"via":["s"],"canonical":true}}`

### Requirement: Subspace child link
After the subspace is created, the client SHALL send `PUT /rooms/<parent>/state/m.space.child/<new>` with `{"via":[<user's server>]}`. On success it shows `Created space <name> in <parent name>`, reloads the parent's space buffer and opens the new space's buffer. On failure it shows `Created space <name>, but could not add it to <parent name>: <e>` and still opens the new space's buffer. A failed creation sends no child request.

#### Scenario: Subspace added
- **WHEN** the subspace `Docs` is created as `!new:s` in `!sp:s` (`Neovim Brasil`)
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!new:s` with `{"via":["s"]}` is sent, `Created space Docs in Neovim Brasil` is shown, the hierarchy of `!sp:s` is fetched again and the space buffer of `!new:s` opens

#### Scenario: Child link refused
- **WHEN** the subspace is created and the child request returns `403` with error `Forbidden`
- **THEN** `Created space Docs, but could not add it to Neovim Brasil: Forbidden` is shown and the space buffer of `!new:s` opens

#### Scenario: Parent buffer killed
- **WHEN** the buffer of `!sp:s` is killed before the creation and child requests answer
- **THEN** no error is signalled, `Created space Docs in Neovim Brasil` is shown and the space buffer of `!new:s` opens

#### Scenario: Subspace creation fails
- **WHEN** the creation request of a subspace returns `400`
- **THEN** `Error creating space: <e>` is shown and no `m.space.child` request is sent

## MODIFIED Requirements

### Requirement: Space commands outside a space buffer
The commands that reload the space, add a room to the space, remove a room from its parent space, toggle whether a room is suggested, create a subspace, or quit the space buffer SHALL stay available by name (`M-x`). Run outside a space buffer, each SHALL signal a user error `Not in a space buffer`, send no request, and leave every buffer as it was. A line of a space buffer yanked into another buffer SHALL NOT count as a space buffer. Inside a space buffer they behave as before.

#### Scenario: Reload outside a space buffer
- **WHEN** the user runs `M-x neoment-space-reload` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no hierarchy request is sent

#### Scenario: Add room outside a space buffer
- **WHEN** the user runs `M-x neoment-space-add-room` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no room picker is shown and no state event is sent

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
