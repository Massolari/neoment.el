# Spec Delta

## ADDED Requirements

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

## REMOVED Requirements

### Requirement: Rooms are created unencrypted
**Reason**: Neoment can now read and write in encrypted rooms, so it can create them.
**Migration**: "Encryption choice", "Encryption in the create request" and "Public rooms and spaces are not encrypted" replace it. Answer `no` to the encryption question to create a room as before.
