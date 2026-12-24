# Spec Delta

## ADDED Requirements

### Requirement: Start a direct message by name
`neoment-direct-message` SHALL read `Direct message (user id or name): ` with `completing-read`, offering the members of direct chats and of joined rooms with at most 50 joined members (except the user) and accepting any text. A user id SHALL be handled as "Join a direct message" describes; other non-blank text SHALL be searched in the user directory (see room-moderation) with results labelled `Direct message`, and the pick handled the same way.

#### Scenario: Name opens an existing DM
- **WHEN** the user types `bob`, the directory search answers `@bob:s`, the user picks it, and a 2-member room with the user and `@bob:s` exists
- **THEN** `Opening existing DM with @bob:s` is shown, that room opens and no room is created

#### Scenario: Name creates a DM
- **WHEN** the user types `carol`, picks `@carol:s` from the results, and no DM with `@carol:s` exists
- **THEN** `POST /_matrix/client/v3/createRoom` is sent with `{"invite":["@carol:s"],"is_direct":true,"preset":"trusted_private_chat"}`, as `neoment-join` sends for `@carol:s`

#### Scenario: User id skips the search
- **WHEN** the user types `@bob:s`
- **THEN** no user directory search is sent and the DM with `@bob:s` is opened or created

#### Scenario: Blank answer
- **WHEN** the user answers `Direct message (user id or name): ` with only spaces
- **THEN** nothing is sent

### Requirement: Direct message command requires login
`neoment-direct-message` SHALL show `Not logged in` and ask nothing when there is no active session.

#### Scenario: Logged out
- **WHEN** the user runs `neoment-direct-message` without a session
- **THEN** `Not logged in` is shown and no prompt is asked

### Requirement: Direct message entry points
`neoment-direct-message` SHALL be reachable from the `neoment-command` subcommand `direct_message` and from the key `m`, labelled `Direct message`, in the Rooms column of the Neoment menu. `neoment-join` SHALL keep reading `Room id, alias or user: ` and SHALL NOT search the user directory.

#### Scenario: Subcommand
- **WHEN** the user picks `direct_message` in `neoment-command`
- **THEN** `neoment-direct-message` runs

#### Scenario: Menu key
- **WHEN** the user opens the Neoment menu and presses `m`
- **THEN** `neoment-direct-message` runs
