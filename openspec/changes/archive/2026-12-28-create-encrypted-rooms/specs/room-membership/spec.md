# Spec Delta

## ADDED Requirements

### Requirement: Encryption of a new direct message
When the encryption helper is installed (see room-creation, "Encryption choice"), a new direct message SHALL be created encrypted, with the event of room-creation, "Encryption in the create request". Otherwise it SHALL be created unencrypted. No question SHALL be asked in either case. An existing direct message SHALL be opened as it is.

#### Scenario: With the helper
- **WHEN** the helper is installed, the user joins `@bob:s` and no DM with Bob exists
- **THEN** the create request has `invite` `["@bob:s"]`, `is_direct` true, `preset` `trusted_private_chat` and the `m.room.encryption` event in `initial_state`, and no question is asked

#### Scenario: Without the helper
- **WHEN** the helper is not installed and the user creates a DM with `@bob:s`
- **THEN** the create request has no `initial_state` and no question is asked

#### Scenario: Encryption off or starting
- **WHEN** the helper is installed but encryption is off or still starting, and the user creates a DM with `@bob:s`
- **THEN** the DM is created encrypted

#### Scenario: Existing unencrypted DM
- **WHEN** the helper is installed and an unencrypted DM with `@bob:s` exists
- **THEN** that room opens, no room is created and its encryption is not changed

## MODIFIED Requirements

### Requirement: Join a direct message
When the target starts with `@`, `neoment-join` SHALL open an existing DM if one exists: a room with exactly 2 members, the user and the target. It shows `Opening existing DM with <u>`. Otherwise it SHALL show `Creating DM with <u>...` and `POST /createRoom` with `{invite:[user], is_direct:true, preset:"trusted_private_chat"}`, plus the event of "Encryption of a new direct message", then show `Created DM with <u>` and open the room.

#### Scenario: Existing DM
- **WHEN** the user joins `@bob:s` and a 2-member room with the user and Bob exists
- **THEN** that room opens and no room is created

### Requirement: Direct message creation shares the create room request
Creating a direct message SHALL go through the shared create room request (see room-creation). An answer without a room id SHALL show `Failed to create DM: No room id in the answer` and open nothing.

#### Scenario: New DM
- **WHEN** the encryption helper is not installed, the user joins `@bob:s`, no DM with Bob exists, and the server answers `{"room_id": "!dm:s"}`
- **THEN** `POST /_matrix/client/v3/createRoom` is sent with `{"invite":["@bob:s"],"is_direct":true,"preset":"trusted_private_chat"}`, `Created DM with @bob:s` is shown and `!dm:s` opens

#### Scenario: DM answer without a room id
- **WHEN** the user joins `@bob:s`, no DM with Bob exists, and the server answers `200` with `{}`
- **THEN** `Failed to create DM: No room id in the answer` is shown and no room opens

### Requirement: Start a direct message by name
`neoment-direct-message` SHALL read `Direct message (user id or name): ` with `completing-read`, offering the members of direct chats and of joined rooms with at most 50 joined members (except the user) and accepting any text. A user id SHALL be handled as "Join a direct message" describes; other non-blank text SHALL be searched in the user directory (see room-moderation) with results labelled `Direct message`, and the pick handled the same way.

#### Scenario: Name opens an existing DM
- **WHEN** the user types `bob`, the directory search answers `@bob:s`, the user picks it, and a 2-member room with the user and `@bob:s` exists
- **THEN** `Opening existing DM with @bob:s` is shown, that room opens and no room is created

#### Scenario: Name creates a DM
- **WHEN** the encryption helper is not installed, the user types `carol`, picks `@carol:s` from the results, and no DM with `@carol:s` exists
- **THEN** `POST /_matrix/client/v3/createRoom` is sent with `{"invite":["@carol:s"],"is_direct":true,"preset":"trusted_private_chat"}`, as `neoment-join` sends for `@carol:s`

#### Scenario: User id skips the search
- **WHEN** the user types `@bob:s`
- **THEN** no user directory search is sent and the DM with `@bob:s` is opened or created

#### Scenario: Blank answer
- **WHEN** the user answers `Direct message (user id or name): ` with only spaces
- **THEN** nothing is sent
