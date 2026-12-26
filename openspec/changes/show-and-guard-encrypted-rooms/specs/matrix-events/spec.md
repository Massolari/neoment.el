# Spec Delta

## ADDED Requirements

### Requirement: Encrypted messages count as messages
A placeholder (see matrix-encryption "Encrypted message placeholder") SHALL follow the message rules for last activity, unread activity, thread reply counts, notification candidates, ignored users and the last message an unopened room keeps. An encrypted event that adds no placeholder SHALL change none of these.

#### Scenario: Unread room
- **WHEN** Bob's encrypted message arrives in a room that is not open
- **THEN** the room is unread and its last message is the placeholder

#### Scenario: Encrypted reaction
- **WHEN** an encrypted event with the `rel_type` `m.annotation` arrives
- **THEN** the room's last activity and unread state do not change

### Requirement: Encrypted messages ignore plaintext edits
A plaintext `m.replace` event targeting an encrypted message SHALL be ignored, whether it arrives live, bundled with the encrypted event, or for a quoted message. A plaintext reaction SHALL be shown on the placeholder.

#### Scenario: Plaintext edit
- **WHEN** an `m.room.message` edit from the same sender targets the encrypted message `$e`
- **THEN** `$e` still shows the placeholder text and is not marked as edited

#### Scenario: Plaintext reaction
- **WHEN** Alice reacts 👍 in the clear to the encrypted message `$e`
- **THEN** the placeholder of `$e` shows the 👍 reaction

### Requirement: Redacted encrypted messages
Redacting an encrypted message SHALL replace its placeholder with the usual redaction text, live or when the event arrives already redacted. Redacting an encrypted event that added no placeholder SHALL change no message.

#### Scenario: Live redaction
- **WHEN** the encrypted message `$e` is redacted
- **THEN** it is shown as a redacted message and no longer as a placeholder

#### Scenario: Redacted before it arrived
- **WHEN** a history page holds an `m.room.encrypted` event with `unsigned.redacted_because`
- **THEN** the redaction text is shown
