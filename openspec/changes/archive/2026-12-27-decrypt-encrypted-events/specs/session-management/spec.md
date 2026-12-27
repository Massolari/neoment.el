# Spec Delta

## MODIFIED Requirements

### Requirement: Cached encrypted message
The cached message SHALL record under `is_undecryptable` whether it comes from an encrypted event or shows an encrypted edit, reaction or poll vote. Such a message SHALL be saved without text, attachment, mentions, reactions, poll and edit, whether or not it was decrypted, and loading it SHALL give a placeholder, with the placeholder text that applies at that moment. A cache without the key SHALL load the message as a normal one and SHALL NOT signal an error.

#### Scenario: Placeholder survives a restart
- **WHEN** a room whose last message is encrypted is saved and the session is restored
- **THEN** the restored message is still a placeholder

#### Scenario: Older cache
- **WHEN** a cached message has no `is_undecryptable` key
- **THEN** it loads as a normal message

#### Scenario: Helper installed since then
- **WHEN** a placeholder was saved without the helper installed and is loaded after installing it
- **THEN** its text no longer says that encryption support is not installed

#### Scenario: Decrypted message
- **WHEN** the last message of a room was decrypted to `secret`, edited and reacted to, and the session is saved
- **THEN** the cached message has its original event id, sender and timestamp and `is_undecryptable` true, and `cache.json` does not hold `secret`, the edited text or the reaction

#### Scenario: Redacted message
- **WHEN** the last message of a room was encrypted and then redacted, and the session is saved
- **THEN** it is saved and restored as a redacted message
