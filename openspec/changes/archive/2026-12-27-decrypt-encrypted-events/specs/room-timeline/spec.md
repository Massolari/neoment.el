# Spec Delta

## MODIFIED Requirements

### Requirement: Placeholder face
The text of a placeholder SHALL be shown in the face `neoment-undecryptable`, in the timeline, in thread buffers and in reply quotes. Its time and sender SHALL look like those of any message. Once decrypted, the message SHALL be shown in the usual faces.

#### Scenario: Placeholder in the timeline
- **WHEN** a room shows an encrypted message from Bob
- **THEN** the margin shows its time and Bob's name, and the placeholder text has the face `neoment-undecryptable`

#### Scenario: Decrypted
- **WHEN** Bob's message is decrypted to `**hi**`
- **THEN** it is shown as the same message is in an unencrypted room
