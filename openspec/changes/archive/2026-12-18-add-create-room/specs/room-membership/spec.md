# Spec Delta

## ADDED Requirements

### Requirement: Direct message creation shares the create room request
Creating a direct message SHALL go through the shared create room request (see room-creation), with the same body as before. An answer without a room id SHALL show `Failed to create DM: No room id in the answer` and open nothing.

#### Scenario: New DM
- **WHEN** the user joins `@bob:s`, no DM with Bob exists, and the server answers `{"room_id": "!dm:s"}`
- **THEN** `POST /_matrix/client/v3/createRoom` is sent with `{"invite":["@bob:s"],"is_direct":true,"preset":"trusted_private_chat"}`, `Created DM with @bob:s` is shown and `!dm:s` opens

#### Scenario: DM answer without a room id
- **WHEN** the user joins `@bob:s`, no DM with Bob exists, and the server answers `200` with `{}`
- **THEN** `Failed to create DM: No room id in the answer` is shown and no room opens
