# room-creation Specification

## Purpose

Lets the user create new Matrix rooms from Neoment, either on their own or as a child of a space, entirely from the keyboard through minibuffer prompts.

## Requirements

### Requirement: Create room request
Every room creation (rooms, direct messages and spaces) SHALL send `POST /_matrix/client/v3/createRoom` with the creation options as the JSON body. On success the result SHALL be the `room_id` of the answer. An answer without a string `room_id` SHALL be an error `No room id in the answer`. A server error SHALL be passed on unchanged.

#### Scenario: Room created
- **WHEN** a room is created and the server answers `{"room_id": "!new:s"}`
- **THEN** the result is the room id `!new:s`

#### Scenario: Answer without a room id
- **WHEN** the server answers `200` with `{}`
- **THEN** the result is the error `No room id in the answer`

#### Scenario: Server error
- **WHEN** the server answers `400` with `{"errcode": "M_ROOM_IN_USE", "error": "Room alias already taken"}`
- **THEN** the result is that error, with message `Room alias already taken`

### Requirement: Create room command requires login
The create room command SHALL show `Not logged in`, ask nothing and send no request when there is no active session.

#### Scenario: Create while logged out
- **WHEN** the user runs `neoment-create-room` without a session
- **THEN** `Not logged in` is shown, no prompt is shown and no request is sent

### Requirement: Room name prompt
The command SHALL first ask `Room name: `. A blank answer SHALL ask again with `Room name (required): ` until a non-blank name is given; `C-g` cancels without a request. The name SHALL be sent trimmed.

#### Scenario: Blank name asked again
- **WHEN** the user answers `   ` and then `Project X `
- **THEN** the prompt `Room name (required): ` is shown after the blank answer, and the request has `name` `Project X`

### Requirement: Room topic prompt
After the name, the command SHALL ask `Topic (empty to skip): `. A non-blank answer SHALL be sent trimmed as `topic`; a blank answer SHALL leave `topic` out of the request.

#### Scenario: Topic skipped
- **WHEN** the user answers the topic prompt with an empty string
- **THEN** the request has no `topic` key

#### Scenario: Topic given
- **WHEN** the user answers `Planning for X`
- **THEN** the request has `topic` `Planning for X`

### Requirement: Join rule choice
The command SHALL ask `Who can join <name>?` with one-key choices `i` (invite only) and `p` (public); in a space, also `s` (space members). Invite only SHALL send `preset` `private_chat`; public SHALL send `preset` `public_chat`.

#### Scenario: Invite only room
- **WHEN** the user picks `i`
- **THEN** the request has `preset` `private_chat` and no `room_alias_name` and no `visibility`

#### Scenario: Public room
- **WHEN** the user picks `p`
- **THEN** the request has `preset` `public_chat`

#### Scenario: No space choice outside a space
- **WHEN** the user creates a room from the rooms list
- **THEN** the join choice offers only `i` and `p`

### Requirement: Public room address
For a public room the command SHALL ask `Address: #` for the alias localpart. A leading `#` SHALL be dropped and the answer trimmed. A blank answer, or one with `:` or whitespace, SHALL ask again with `Address (no spaces or ':'): #`. The localpart SHALL be sent as `room_alias_name`.

#### Scenario: Address given
- **WHEN** the user picks public and answers `#my-room`
- **THEN** the request has `room_alias_name` `my-room`

#### Scenario: Invalid address asked again
- **WHEN** the user answers `my room:s` and then `my-room`
- **THEN** the prompt `Address (no spaces or ':'): #` is shown once, and the request has `room_alias_name` `my-room`

### Requirement: Room directory publication
For a public room the command SHALL ask `Publish <name> in the room directory of <server>?` (y or n), `<server>` being the user's server. Yes SHALL send `visibility` `public`; no SHALL leave `visibility` out. Rooms that are not public SHALL NOT be asked and SHALL NOT send `visibility`.

#### Scenario: Published
- **WHEN** the user creates the public room `Project X` on server `s` and answers `y`
- **THEN** the question `Publish Project X in the room directory of s?` was asked and the request has `visibility` `public`

#### Scenario: Not published
- **WHEN** the user answers `n`
- **THEN** the request has no `visibility` key

### Requirement: Invite prompt
The command SHALL ask `Invite (comma-separated user ids, empty to skip): ` with multiple completion over the user ids of the joined members of the joined rooms that are direct chats or have at most 50 joined members, without the user. Entries SHALL be trimmed, and duplicates and the user's own id dropped. A non-empty list SHALL be sent as `invite`; an empty one SHALL leave `invite` out.

#### Scenario: Invite users
- **WHEN** the user answers `@bob:s, @carol:t`
- **THEN** the request has `invite` `["@bob:s", "@carol:t"]`

#### Scenario: Nobody invited
- **WHEN** the user answers with an empty string
- **THEN** the request has no `invite` key

#### Scenario: Completion candidates
- **WHEN** the user `@me:s` is in a room with `@bob:s` and `@me:s`
- **THEN** `@bob:s` is a completion candidate and `@me:s` is not

#### Scenario: Members of a large room are not candidates
- **WHEN** `@x:s` is only a member of a joined room with 51 or more joined members that is not a direct chat
- **THEN** `@x:s` is not a completion candidate, and typing `@x:s` still invites them

### Requirement: Invalid invitees asked again
An invite entry that is not a user id (`@localpart:server`) SHALL be searched in the user directory (see room-moderation, "Find a user in the user directory"), the first such entry first, with results labelled `Invite` and excluding the other entries. The pick SHALL replace the entry, and the invite prompt SHALL be asked again with the entries filled in as its initial input. No request SHALL be sent until every entry is a user id or the list is empty.

#### Scenario: Invalid entry
- **WHEN** the user answers `bob`, the directory search for `bob` answers `@bob:s`, the user picks `@bob:s`, and then confirms the invite prompt filled in with `@bob:s, `
- **THEN** `Not a user id: bob` is not shown and the request has `invite` `["@bob:s"]`

#### Scenario: Name resolved among ids
- **WHEN** the user answers `bob, @carol:t`, picks `@bob:s` from the results for `bob`, and confirms the invite prompt filled in with `@bob:s, @carol:t, `
- **THEN** the request has `invite` `["@bob:s", "@carol:t"]`

#### Scenario: Lone @ asked again
- **WHEN** the user answers `@`
- **THEN** no request is sent and the invite prompt is asked again with the prefix `Not a user id: @. `

#### Scenario: Nothing sent before every entry is an id
- **WHEN** the user answers `bob` and the directory search is still pending
- **THEN** no `createRoom` request has been sent

### Requirement: Create room result
Before the request the command SHALL show `Creating room <name>...`. On success it SHALL show `Created room <name>` and open the new room next to the rooms list. On failure it SHALL show `Failed to create room: <e>`, `<e>` being the server's error message, and open nothing.

#### Scenario: Success
- **WHEN** the server answers `{"room_id": "!new:s"}` for the room `Project X`
- **THEN** `Created room Project X` is shown and the room `!new:s` opens

#### Scenario: Address taken
- **WHEN** the server answers `400` `M_ROOM_IN_USE` with error `Room alias already taken`
- **THEN** `Failed to create room: Room alias already taken` is shown and no room opens

### Requirement: Create a room in a space
Before any prompt or request, creating a room in a space SHALL refuse with `Join this space to create a room in it` when the user is not a member of the space (see "Room in a space membership"), and with `You do not have permission to manage rooms in this space` when the user may not manage its children. Otherwise it SHALL ask the questions of the create room command, with the `s` join choice added.

#### Scenario: Not a member
- **WHEN** the user has not joined the space `!sp:s` and creates a room in it
- **THEN** `Join this space to create a room in it` is shown, no prompt is shown and no request is sent

#### Scenario: No permission
- **WHEN** the user may not manage the children of the space `!sp:s` and creates a room in it
- **THEN** `You do not have permission to manage rooms in this space` is shown, no prompt is shown and no request is sent

### Requirement: Room in a space membership
For "Create a room in a space", a space the same user created in this session SHALL count as joined while sync has not delivered it yet. Any other space not known locally, such as an unjoined space previewed in a space buffer, SHALL NOT count as joined, even though its power levels are unknown.

#### Scenario: Previewed space
- **WHEN** the user creates a room in the buffer of `!abc:s`, an unjoined space that is not known locally
- **THEN** `Join this space to create a room in it` is shown, no prompt is shown and no request is sent, so no room is created that could not be added to the space

### Requirement: Space parent of a room created in a space
A room created in the space `<space>` SHALL be created with an `initial_state` event of type `m.space.parent`, state key `<space>` and content `{"via": [<user's server>], "canonical": true}`.

#### Scenario: Parent in initial state
- **WHEN** the user `@me:s` creates an invite-only room in the space `!sp:s`
- **THEN** the create request's `initial_state` has `{"type": "m.space.parent", "state_key": "!sp:s", "content": {"via": ["s"], "canonical": true}}`

### Requirement: Space child of a room created in a space
After the room `<room>` is created in `<space>`, the client SHALL send `PUT /rooms/<space>/state/m.space.child/<room>` with `{"via": [<user's server>]}`. On success it SHALL show `Created <name> in <space name>`, open the room and reload the space buffer. If that request fails it SHALL show `Created <name>, but could not add it to <space name>: <e>` and still open the room.

#### Scenario: Child added
- **WHEN** the room `!new:s` named `dev` is created in `!sp:s` named `Neovim Brasil` by a user on `s`
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!new:s` with `{"via":["s"]}` is sent, `Created dev in Neovim Brasil` is shown, `!new:s` opens and the hierarchy is fetched again

#### Scenario: Child refused
- **WHEN** the room is created but the `m.space.child` request returns `403` with error `Forbidden`
- **THEN** `Created dev, but could not add it to Neovim Brasil: Forbidden` is shown and `!new:s` opens

#### Scenario: Creation fails
- **WHEN** the create request fails
- **THEN** `Failed to create room: <e>` is shown and no `m.space.child` request is sent

### Requirement: Rooms restricted to space members
The `s` choice SHALL send `preset` `private_chat` and an `initial_state` event `m.room.join_rules` (state key empty) with `{"join_rule": "restricted", "allow": [{"type": "m.room_membership", "room_id": <space>}]}`.

#### Scenario: Space members room
- **WHEN** the user picks `s` when creating a room in `!sp:s`
- **THEN** the request has `preset` `private_chat` and `initial_state` has the `m.room.join_rules` event with `join_rule` `restricted` and `allow` `[{"type":"m.room_membership","room_id":"!sp:s"}]`, besides the `m.space.parent` event

### Requirement: Room version for restricted rooms
For the `s` choice the client SHALL read `GET /_matrix/client/v3/capabilities` before creating. When `m.room_versions.default` is a number of 8 or more, `room_version` SHALL be left out; otherwise it SHALL be the highest numeric `stable` version of 8 or more in `available`. With none, it SHALL show `The server does not support rooms restricted to space members` and create nothing.

#### Scenario: Default version supports restricted rooms
- **WHEN** the capabilities have `m.room_versions` `{"default": "10", "available": {"10": "stable"}}`
- **THEN** the create request has no `room_version`

#### Scenario: Old default version
- **WHEN** the capabilities have `{"default": "6", "available": {"6": "stable", "9": "stable", "10": "stable", "11": "unstable"}}`
- **THEN** the create request has `room_version` `10`

#### Scenario: No suitable version
- **WHEN** the capabilities have `{"default": "6", "available": {"6": "stable", "7": "stable"}}`
- **THEN** `The server does not support rooms restricted to space members` is shown and no create request is sent

#### Scenario: Other choices do not read capabilities
- **WHEN** the user picks `i` or `p`
- **THEN** no capabilities request is sent

### Requirement: Capabilities failure
When the capabilities request fails for the `s` choice, the client SHALL show `Failed to create room: <e>` and send no create request.

#### Scenario: Capabilities error
- **WHEN** the capabilities request returns `500` with error `Internal error`
- **THEN** `Failed to create room: Internal error` is shown and no create request is sent

### Requirement: Create room entry points
Creating a room SHALL be reachable as `M-x neoment-create-room`, as the `create_room` subcommand of `neoment-command`, and as `R` "Create a room" in the Rooms group of `neoment-menu`.

#### Scenario: Dispatcher
- **WHEN** the user runs `neoment-command` and picks `create_room`
- **THEN** the create room command runs

#### Scenario: Global menu
- **WHEN** the user opens `neoment-menu` and presses `R`
- **THEN** the create room command runs

### Requirement: Unresolved invitees
When the directory search of an invite entry finds nobody or fails, the invite prompt SHALL be asked again with the entries unchanged as its initial input, and the message (`No users found for "<term>"` or `Failed to search users: <error>`) followed by `. ` at the start of the prompt.

#### Scenario: No user found
- **WHEN** the user answers `zzz, @carol:t` and the directory finds nobody for `zzz`
- **THEN** the invite prompt is asked again as `No users found for "zzz". Invite (comma-separated user ids, empty to skip): ` with `zzz, @carol:t, ` as its initial input

#### Scenario: Search fails
- **WHEN** the user answers `bob` and the directory search answers `500`
- **THEN** the invite prompt is asked again starting with `Failed to search users: HTTP 500. ` and no `createRoom` request is sent

### Requirement: Leaving the invitee results prompt
A blank answer at the results prompt of an invite entry SHALL ask the invite prompt again with the entries unchanged as its initial input (the unresolved entry still in place), so the entry can be fixed or removed, and send nothing. Only `C-g` at the results prompt SHALL cancel the room creation, silently, sending nothing.

#### Scenario: Blank answer at the results prompt
- **WHEN** the user answers `bob, @carol:t`, the directory search for `bob` answers `@bob:s`, and the user answers the results prompt with an empty string
- **THEN** the invite prompt is asked again as `Invite (comma-separated user ids, empty to skip): ` with `bob, @carol:t, ` as its initial input, and no `createRoom` request is sent

#### Scenario: Quit the results prompt
- **WHEN** the user presses `C-g` at the results prompt of an invite entry
- **THEN** no `createRoom` request is sent and no error is shown

### Requirement: Encryption choice
After the join choice, for a room that is not public, the command SHALL ask `Encrypt <name>` for `yes` or `no` and accept nothing else. An empty answer SHALL take the default, which the prompt names: `yes` when the encryption helper is installed, else `no`. The helper SHALL count as installed when its program is found, whether or not it is running.

#### Scenario: Default with the helper
- **WHEN** the helper is installed and the user creates the invite-only room `Project X`, answering `Encrypt Project X (default yes): ` with `RET`
- **THEN** the room is created encrypted

#### Scenario: Default without the helper
- **WHEN** the helper is not installed and the user answers `Encrypt Project X (default no): ` with `RET`
- **THEN** the room is created unencrypted and no other question about encryption is asked

#### Scenario: Turned down
- **WHEN** the helper is installed and the user answers `no`
- **THEN** the room is created unencrypted

#### Scenario: Room for space members
- **WHEN** the helper is installed and the user creates a room in a space with the join choice `s`
- **THEN** the encryption question is asked, with the default `yes`

#### Scenario: Encryption off or starting
- **WHEN** the helper is installed but encryption is off or still starting
- **THEN** the default is `yes` and no warning is shown

#### Scenario: Helper disabled
- **WHEN** `neoment-crypto-program` is nil
- **THEN** the default is `no`

#### Scenario: Quit
- **WHEN** the user presses `C-g` at the encryption question
- **THEN** no request is sent

### Requirement: Encryption chosen without the helper
When the user chooses encryption and the helper is not installed, the command SHALL ask `Neoment cannot read or write in an encrypted room without the encryption helper. Create it encrypted anyway?` (y or n), with the hint of matrix-encryption, "Hints to the install command", after `helper`. Yes SHALL go on with encryption; no SHALL ask the encryption question again. No request SHALL be sent before the answer.

#### Scenario: Going on
- **WHEN** the helper is not installed, `neoment-crypto-program` has its default value, and the user answers `yes` to the encryption question and `y` to `Neoment cannot read or write in an encrypted room without the encryption helper (M-x neoment-crypto-install). Create it encrypted anyway? `
- **THEN** the room is created encrypted

#### Scenario: Backing out
- **WHEN** the user answers `yes`, then `n` to the warning, then `RET` to the encryption question
- **THEN** the encryption question was asked twice and the room is created unencrypted

#### Scenario: Quit at the warning
- **WHEN** the user presses `C-g` at the warning
- **THEN** no request is sent

#### Scenario: Own program not found
- **WHEN** `neoment-crypto-program` names another program, which is not found, and the user chooses encryption
- **THEN** the warning does not name `M-x neoment-crypto-install`

### Requirement: Encryption in the create request
An encrypted room SHALL be created with an `initial_state` event of type `m.room.encryption`, empty state key and content `{"algorithm": "m.megolm.v1.aes-sha2"}`, so that it is encrypted from its first message. The request for an unencrypted room SHALL have no such event.

#### Scenario: Encrypted room
- **WHEN** the user creates an encrypted invite-only room outside a space
- **THEN** the request's `initial_state` is `[{"type": "m.room.encryption", "state_key": "", "content": {"algorithm": "m.megolm.v1.aes-sha2"}}]`

#### Scenario: Encrypted room for space members
- **WHEN** the user creates an encrypted room with the join choice `s` in `!sp:s`
- **THEN** `initial_state` has the `m.space.parent`, `m.room.join_rules` and `m.room.encryption` events

#### Scenario: Unencrypted room
- **WHEN** the user creates an unencrypted room
- **THEN** the request has no `m.room.encryption` event

### Requirement: Public rooms and spaces are not encrypted
A public room SHALL be created unencrypted without asking about encryption, and so SHALL every space and subspace, whether or not the helper is installed.

#### Scenario: Public room
- **WHEN** the helper is installed and the user creates a public room
- **THEN** no question about encryption is asked and the request has no `m.room.encryption` event

#### Scenario: Private space
- **WHEN** the helper is installed and the user creates an invite-only space, or a subspace for space members
- **THEN** no question about encryption is asked and the request has no `m.room.encryption` event
