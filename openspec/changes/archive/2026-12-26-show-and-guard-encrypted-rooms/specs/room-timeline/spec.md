# Spec Delta

## ADDED Requirements

### Requirement: Placeholder face
The text of a placeholder SHALL be shown in the face `neoment-undecryptable`, in the timeline, in thread buffers and in reply quotes. Its time and sender SHALL look like those of any message.

#### Scenario: Placeholder in the timeline
- **WHEN** a room shows an encrypted message from Bob
- **THEN** the margin shows its time and Bob's name, and the text `Unable to decrypt: encryption is not supported yet` has the face `neoment-undecryptable`

### Requirement: Encrypted marker in the header line
The header line of the room and thread buffers of a room known to be encrypted SHALL show ` [encrypted]` right after the room name, before the call marker and the topic.

#### Scenario: Encrypted room with a topic
- **WHEN** the encrypted room "dev" has topic "Daily chat"
- **THEN** the header line shows `dev [encrypted] - Daily chat`

#### Scenario: Unknown encryption
- **WHEN** the encryption of a room is unknown
- **THEN** its header line has no marker
