# Spec Delta

## ADDED Requirements

### Requirement: Cached encrypted message
The cached message SHALL record under `is_undecryptable` whether it is an encrypted message's placeholder, and loading it SHALL restore that. A cache without the key SHALL load the message as a normal one and SHALL NOT signal an error.

#### Scenario: Placeholder survives a restart
- **WHEN** a room whose last message is encrypted is saved and the session is restored
- **THEN** the restored message is still a placeholder

#### Scenario: Older cache
- **WHEN** a cached message has no `is_undecryptable` key
- **THEN** it loads as a normal message
