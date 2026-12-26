# Spec Delta

## ADDED Requirements

### Requirement: Encrypted message preview
When the last message of a room is an encrypted one, its preview SHALL show `Encrypted message` as the content, in every preview style, instead of an older message or the placeholder text.

#### Scenario: Newest message is encrypted
- **WHEN** a room's last readable message is `hi` and an encrypted message follows it
- **THEN** the preview shows `Encrypted message`

#### Scenario: After a restart
- **WHEN** the session is restored and the room's saved last message is encrypted
- **THEN** the preview shows `Encrypted message`
