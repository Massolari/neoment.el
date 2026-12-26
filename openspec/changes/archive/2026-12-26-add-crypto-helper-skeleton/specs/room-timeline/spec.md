# Spec Delta

## MODIFIED Requirements

### Requirement: Placeholder face
The text of a placeholder SHALL be shown in the face `neoment-undecryptable`, in the timeline, in thread buffers and in reply quotes. Its time and sender SHALL look like those of any message.

#### Scenario: Placeholder in the timeline
- **WHEN** a room shows an encrypted message from Bob
- **THEN** the margin shows its time and Bob's name, and the placeholder text has the face `neoment-undecryptable`
