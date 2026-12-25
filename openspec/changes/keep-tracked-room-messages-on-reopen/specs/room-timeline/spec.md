# Spec Delta

## ADDED Requirements

### Requirement: Reopening a room next to its thread buffer
When a thread buffer keeps a room tracked, opening its room buffer SHALL keep the room's messages, raw events, gaps, thread history and history token. With a token or `End`, the buffer SHALL show the kept messages at once, point at the newest, and SHALL NOT load the first history page that Opening loads data asks for. With no token, that page SHALL be loaded from the sync token and merged with the kept messages.

#### Scenario: Reopen the room while its thread buffer is open
- **WHEN** the room buffer was killed while a thread buffer of the same room stayed open, and the user opens the room again
- **THEN** the new room buffer shows the messages the room had loaded, newest last, with point at the end, no history page is requested, and the thread buffer still shows the thread root and its replies

#### Scenario: Messages that arrived while only the thread buffer was open
- **WHEN** the room buffer was killed while a thread buffer of the same room stayed open, a sync then delivered new messages of the room, and the user opens the room again
- **THEN** the new room buffer shows those new messages after the ones loaded before

#### Scenario: Reopen after the whole history was loaded
- **WHEN** the room's whole history was loaded (`prev_batch` is `End`), the room buffer was killed while a thread buffer stayed open, and the user opens the room again
- **THEN** the new room buffer shows the whole history, and loading more says `No more messages to load`

#### Scenario: Older history after reopening
- **WHEN** the room buffer was reopened next to its thread buffer and the user loads more history
- **THEN** the request continues from the history token kept from before, and the older messages are added before the kept ones

#### Scenario: Gap recorded while only the thread buffer was open
- **WHEN** a limited sync recorded a gap in the room while only a thread buffer of it was open, and the user opens the room again
- **THEN** the room buffer shows the gap's messages once loaded, or its missing messages line at its place while they are not

#### Scenario: Thread history keeps working after reopening
- **WHEN** the room buffer was reopened next to an open thread buffer, and the user loads more replies in that thread buffer or opens the thread again
- **THEN** the thread's loaded replies are still shown, its next page continues from where it stopped, and the new replies are shown

#### Scenario: Open the room of a thread opened on its own
- **WHEN** a thread buffer was opened while the room had no room buffer and no history loaded, and the user opens the room
- **THEN** the room's first history page is loaded from the sync token, the room buffer shows it together with the messages the room received meanwhile, and the thread buffer still shows the thread root and its replies
