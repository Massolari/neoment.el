# Spec Delta

## ADDED Requirements

### Requirement: Limited timelines are filled
When a `limited` timeline with a `prev_batch` arrives for a room with loaded messages, the client SHALL load the events between that sync's `since` token and `prev_batch` with `GET /rooms/<r>/messages?dir=b&limit=50&from=<prev_batch>&to=<since>`, going on from each `end`, and add them to the room without the user closing it. The older-history position used by `P` SHALL NOT change.

#### Scenario: Three messages between two syncs
- **GIVEN** an open room showing `$1`
- **WHEN** `$2`, `$3` and `$4` were sent and a limited sync brings only `$4`
- **THEN** the timeline shows `$1`, `$2`, `$3`, `$4`, once each and in that order

#### Scenario: Load older messages meanwhile
- **WHEN** the user presses `P` while a gap is being loaded
- **THEN** both pages are added, no event is shown twice, and the next `P` goes on from the end of the page `P` loaded

#### Scenario: Limited timeline with nothing before it
- **WHEN** a limited timeline has no `prev_batch`
- **THEN** nothing is requested

### Requirement: End of a gap
A gap SHALL count as filled when a page has no `end`, when its `end` equals its `from`, or when it holds the newest timeline event the room had before the gap. An event that is already known for another reason SHALL NOT end the loading. An empty page with a new `end` SHALL NOT end it either.

#### Scenario: Server stops at the since token
- **WHEN** a page has no `end`
- **THEN** no further page of that gap is requested

#### Scenario: Server ignores the since token
- **WHEN** a page holds the newest event the room had before the gap, and has an `end`
- **THEN** no further page of that gap is requested

#### Scenario: Known event in the middle of a gap
- **WHEN** a page holds an edit already known from an older message's bundled relations, but not the newest event the room had before the gap, and has an `end`
- **THEN** the next page is requested

### Requirement: Limits of gap loading
The client SHALL load at most 5 pages of a gap without a user action. A gap that is not filled then, or whose request fails, SHALL stay recorded with the position reached, and SHALL be loaded further only when the user asks for it.

#### Scenario: Long absence
- **WHEN** 2000 events were sent and the fifth page still has an `end` and does not reach a known end
- **THEN** no sixth page is requested and the gap is still recorded, before the oldest event of the fifth page

#### Scenario: Request fails
- **WHEN** the second page of a gap fails
- **THEN** the events of the first page stay, no retry is sent, and the gap is still recorded, before the oldest event of the first page

### Requirement: Rooms whose gaps are loaded
Gaps SHALL be recorded only for rooms with an open room or thread buffer, and never from the first sync. No gap request SHALL be sent for a room whose first history page has not been loaded; its gaps wait for that page.

#### Scenario: Closed room
- **WHEN** a limited sync arrives for a room without an open buffer
- **THEN** no gap request is sent and only its last message is kept, as before

#### Scenario: First sync
- **WHEN** the first sync brings limited timelines for every room
- **THEN** no gap request is sent

#### Scenario: Room still opening
- **WHEN** a limited sync arrives after the first history page of a room was requested and before it arrives
- **THEN** the gap is requested only after that page arrives, and both are shown

#### Scenario: First page failed
- **WHEN** the first history page fails after a limited sync, and the user presses `P`
- **THEN** the newest page is loaded from the current sync position and the earlier gap is dropped, as that page and the ones before it cover it

### Requirement: One gap request at a time
The client SHALL have at most one gap request in flight, for all rooms together. When several gaps wait, the one that waits for longest SHALL be next; a gap waits again, behind the others, after each page. So the rooms of one sync all get their first page before any gets its second. A request that cannot be sent, or that the user quits, SHALL count as failed. Sync requests SHALL NOT wait for gap requests.

#### Scenario: Reconnection with many open rooms
- **WHEN** one sync brings limited timelines for 30 open rooms
- **THEN** 30 gaps are recorded and one request is sent; the next one is sent when it ends

#### Scenario: One room fails
- **WHEN** the request for one room fails while others wait
- **THEN** the other rooms are still loaded

#### Scenario: Busy room
- **WHEN** a gap waits for its second page while every sync adds a new gap in another room
- **THEN** it gets that page before the gaps that were recorded after it began to wait

#### Scenario: Request cannot be sent
- **WHEN** sending a gap request at the end of a sync signals an error
- **THEN** the sync succeeds, the gap's line offers `RET`, and the next gap is requested

### Requirement: Several gaps in one room
A limited sync that arrives while an earlier gap of the same room is not filled SHALL add a separate gap with its own limits. Each SHALL end where the other begins.

#### Scenario: Second limited sync during a request
- **WHEN** `$5` arrives with a limited sync while the gap before `$4` is being loaded
- **THEN** the events between `$4` and `$5` are loaded too, and every event is shown once, in order

### Requirement: Late gap answers
The answer of a gap request SHALL be ignored when the room was left, its last buffer was closed (also when it was opened again since) or the session ended. Other waiting gaps SHALL then still be loaded.

#### Scenario: Buffer closed during a request
- **WHEN** the user closes the only buffer of a room while its gap is being loaded, and the answer arrives
- **THEN** the room still keeps only its last message, and the next waiting gap is requested

#### Scenario: Buffer closed and opened again
- **WHEN** the buffer is closed and opened again before the answer arrives
- **THEN** the answer is ignored, and the room shows the history loaded by opening it

#### Scenario: New session
- **WHEN** the user logs out during a gap request and logs in again
- **THEN** the gaps of the new session are loaded
