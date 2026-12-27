# Spec Delta

## ADDED Requirements

### Requirement: Send key for an edit of an encrypted message
For an edit of a message that has decrypted parts, in a room not known to be encrypted, `C-c C-c` SHALL show `Encrypted messages cannot be edited`, send nothing, and keep the buffer open and editable with its text.

#### Scenario: Room joined again while editing
- **WHEN** the user edits their decrypted message, the room is left and joined again so that its encryption is unknown, the server would answer 404 for its encryption, and they press `C-c C-c`
- **THEN** `Encrypted messages cannot be edited` is shown, nothing is sent, and the compose buffer stays open and editable with its text

## MODIFIED Requirements

### Requirement: Edit while the encryption is checked
An edit sent to a room of unknown encryption SHALL keep its compose buffer, read-only as while it is being sent, during the fetch. When the room turns out to be encrypted, the edit SHALL go on as an encrypted one. When the send is refused the buffer SHALL become editable again with its text, and the reason SHALL be shown.

#### Scenario: Refused edit
- **WHEN** the user sends an edit to a room of unknown encryption, the fetch answers 200 and the helper is not ready
- **THEN** no edit is sent, the reason is shown and the compose buffer is editable with its text

#### Scenario: Room turns out encrypted with a helper
- **WHEN** the user sends an edit to a room of unknown encryption, the fetch answers 200 and the helper is ready
- **THEN** the edit is sent encrypted and the compose buffer closes

### Requirement: Send key in an encrypted room
In a room known to be encrypted, `C-c C-c` SHALL send a message or an edit without an attachment as in any other room. For an attachment, or when the helper is not ready, it SHALL show the refusal of matrix-encryption "No plaintext in encrypted rooms" or "Encryption not ready", send nothing, show no local echo, and keep the buffer open and editable with its text, reply or edited message, thread and attachment.

#### Scenario: Room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for a new message, the room then became encrypted, the helper is ready, and they press `C-c C-c`
- **THEN** the compose buffer closes and `hello` is sent encrypted

#### Scenario: Edit in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer for an edit, the room then became encrypted, and they press `C-c C-c`
- **THEN** the edit is sent encrypted, and the compose buffer closes when the server confirmed it

#### Scenario: Failed edit
- **WHEN** encrypting an edit fails
- **THEN** the reason is shown, nothing is sent in plaintext, and the compose buffer is editable with its text, for sending it again

#### Scenario: Attachment in a room encrypted while composing
- **WHEN** the user wrote `hello` in a compose buffer with an attachment, the room then became encrypted, and they press `C-c C-c`
- **THEN** `This room is encrypted; Neoment cannot send attachments in it yet` is shown, nothing is sent, no local echo is shown, and the compose buffer stays open and editable containing `hello`

#### Scenario: Helper stopped while composing
- **WHEN** encryption is turned off while the user writes `hello` in an encrypted room, and they press `C-c C-c`
- **THEN** `This room is encrypted and encryption is off` is shown and the buffer stays open with `hello`
