# Spec Delta

## MODIFIED Requirements

### Requirement: Opening loads data
Opening a room buffer SHALL start tracking the room, load the first history page, fetch `GET /rooms/<r>/joined_members` to fill members and display names, and re-render when that data arrives. Killing a room buffer or a thread buffer SHALL stop tracking and release the room's data only when no other room or thread buffer of the same room is still live. A history page requested before the room last stopped being tracked SHALL be ignored when it arrives, while its caller is still told it arrived.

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
