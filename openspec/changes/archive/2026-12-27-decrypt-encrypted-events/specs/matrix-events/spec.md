# Spec Delta

## MODIFIED Requirements

### Requirement: Encrypted messages ignore plaintext edits
A plaintext `m.replace` event targeting an encrypted message, decrypted or not, SHALL be ignored, whether it arrives live, bundled with the encrypted event, or for a quoted message, and also when a later edit is redacted. A plaintext reaction SHALL be shown on the message.

#### Scenario: Plaintext edit
- **WHEN** an `m.room.message` edit from the same sender targets the encrypted message `$e`
- **THEN** `$e` still shows the placeholder text and is not marked as edited

#### Scenario: Plaintext reaction
- **WHEN** Alice reacts 👍 in the clear to the encrypted message `$e`
- **THEN** the placeholder of `$e` shows the 👍 reaction

#### Scenario: Plaintext edit of a decrypted message
- **WHEN** a plaintext edit from the same sender targets the decrypted message `$e`
- **THEN** `$e` keeps its decrypted text and is not marked as edited

#### Scenario: Redacted edit
- **WHEN** a plaintext edit and an encrypted edit target the decrypted message `$e`, and the encrypted one is redacted
- **THEN** `$e` shows its original text, not that of the plaintext edit

### Requirement: Redacted encrypted messages
Redacting an encrypted message SHALL replace its placeholder or decrypted text with the usual redaction text, live or when the event arrives already redacted. Redacting an encrypted edit, reaction or poll vote SHALL undo it when it was applied, and else change no message.

#### Scenario: Live redaction
- **WHEN** the encrypted message `$e` is redacted
- **THEN** it is shown as a redacted message and no longer as a placeholder

#### Scenario: Redacted before it arrived
- **WHEN** a history page holds an `m.room.encrypted` event with `unsigned.redacted_because`
- **THEN** the redaction text is shown

#### Scenario: Decrypted reaction redacted
- **WHEN** a decrypted reaction shown on `$e` is redacted
- **THEN** `$e` no longer shows it

#### Scenario: Decrypted message redacted
- **WHEN** the decrypted message `$e` is redacted and the user presses `V` on it
- **THEN** neither its text nor its ciphertext is shown

### Requirement: Loading poll relations
A poll SHALL be completed with all its `m.reference` relations from the relations endpoint, following `next_batch` for at most 20 pages, when first shown in a tracked room buffer. Only poll responses and ends from the pages, encrypted ones included, SHALL be handled, as history. The load state is not cached. A response that arrives after the room was untracked or its messages cleared SHALL change nothing.

#### Scenario: Paginated relations
- **WHEN** the poll `$p` is first rendered and the relations endpoint returns two pages of responses joined by `next_batch`
- **THEN** both pages are requested, every response is recorded on `$p` once, and the poll is marked loaded

#### Scenario: Other relations skipped
- **WHEN** a relations page holds an `m.room.message` with an `m.reference` relation to `$p`
- **THEN** no message is added for it

#### Scenario: Page cap
- **WHEN** the 20th page still has a `next_batch`
- **THEN** no more pages are requested and the poll is marked incomplete

#### Scenario: Load failure
- **WHEN** the relations request fails
- **THEN** the responses already recorded are kept and the poll is marked failed

#### Scenario: Room untracked meanwhile
- **WHEN** the room buffer is closed before the relations response arrives
- **THEN** the response changes nothing and requests no further page

#### Scenario: Encrypted votes
- **WHEN** a relations page holds an encrypted vote whose key the helper has
- **THEN** the vote is counted

#### Scenario: Encrypted event that is no vote
- **WHEN** a relations page holds an encrypted event that is decrypted to a message
- **THEN** no message is added for it

## ADDED Requirements

### Requirement: Decryption is no new activity
Decrypting an event SHALL change no last activity, unread activity, unread count, read marker or thread reply count, and SHALL NOT change which messages are missing or where the next page of history starts.

#### Scenario: Old message readable
- **WHEN** the key of a message in a room that was read completely arrives
- **THEN** the message shows its text and the room does not become unread

#### Scenario: Missing messages
- **WHEN** a page of missing messages holds only encrypted events
- **THEN** the next page is requested from the same place as in an unencrypted room, whether or not they can be decrypted
