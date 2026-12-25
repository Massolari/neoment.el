# Spec Delta

## ADDED Requirements

### Requirement: Reopening a room next to its thread buffer
When a thread buffer keeps a room tracked, opening its room buffer SHALL keep the room's messages, raw events, gaps, thread history and history token. With a token or `End`, the buffer SHALL show the kept messages at once, point at the newest, and SHALL NOT load a first history page. With no token, that page SHALL be loaded from the sync token and merged with the kept messages.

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

## MODIFIED Requirements

### Requirement: Opening loads data
Opening a room buffer SHALL start tracking the room, load the first history page unless the room is tracked with a history token, fetch `GET /rooms/<r>/joined_members` for members and display names, and re-render on arrival. Killing a room or thread buffer SHALL stop tracking and release the room's data only when no other room or thread buffer of the room is live. A history page requested before the room last stopped being tracked SHALL be ignored, while its caller is still told it arrived.

#### Scenario: Kill room buffer
- **WHEN** the user kills a room buffer and no thread buffer of that room is open
- **THEN** the room is untracked and keeps only its last message

#### Scenario: Kill room buffer while its thread buffer is open
- **WHEN** a room buffer and a thread buffer of the same room are open, and the user kills the room buffer
- **THEN** the room stays tracked, keeps its messages and raw events, the thread buffer still shows the thread root and its replies, and the room list no longer shows the room under Buffers

#### Scenario: Kill the last thread buffer after the room buffer
- **WHEN** the room buffer was killed while a thread buffer of the same room stayed open, and the user then kills that thread buffer
- **THEN** the room is untracked and keeps only its last message

#### Scenario: Kill a thread buffer while the room buffer is open
- **WHEN** a room buffer and a thread buffer of the same room are open, and the user kills the thread buffer
- **THEN** the room stays tracked

#### Scenario: History page arrives after the room was closed
- **WHEN** a history page of a room is still loading, the user kills the last room or thread buffer of that room, and the page then arrives
- **THEN** the page is ignored: the room keeps only its last message and no history token, and opening the room again loads its newest messages

#### Scenario: History page arrives after the room was closed and reopened
- **WHEN** a history page of a room is still loading, the user kills the last room or thread buffer of that room and opens the room again, and the first page arrives before the page of the new buffer
- **THEN** the first page is ignored, the new buffer still waits for its own page, and that page shows the room's newest messages

#### Scenario: History page arrives while only a thread buffer stays open
- **WHEN** a history page of a room is loading, the user kills the room buffer while a thread buffer of that room stays open, and the page then arrives
- **THEN** the page is applied, as the room stayed tracked
