# Spec Delta

## ADDED Requirements

### Requirement: No attachment upload for encrypted rooms
A file or clipboard image SHALL be uploaded for a message only after the room is known to be unencrypted, following the same check as a send (see matrix-encryption). A refusal SHALL be shown as an error, and no compose buffer SHALL open.

#### Scenario: Encrypted room
- **WHEN** the user presses `u` in an encrypted room
- **THEN** the refusal is shown, no file is asked for and nothing is uploaded

#### Scenario: Unknown encryption that turns out encrypted
- **WHEN** the user picks a file in a room of unknown encryption and the encryption fetch answers 200
- **THEN** no upload request is made and the refusal is shown

#### Scenario: Check fails
- **WHEN** the user presses `U` in a room of unknown encryption and the encryption fetch fails
- **THEN** no upload request is made and `Could not check whether the room is encrypted` is shown
