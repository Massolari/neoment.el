# Spec Delta

## MODIFIED Requirements

### Requirement: History pagination
Loading history SHALL `GET /rooms/<r>/messages?limit=20&dir=b&from=<prev_batch token or sync token>`; history loaded to reach the date of a jump to date SHALL use `limit=100`. A present `end` sets `prev_batch = {token: end}`. A missing `end` sets `End`. An empty chunk with `end` SHALL fetch the next page automatically. Messages: `Loading more messages...`, then `Messages loaded` or `Error loading more messages: <e>`. When at `End`: `No more messages to load`.

#### Scenario: Start of history
- **WHEN** the user loads more and `prev_batch` is `End`
- **THEN** `No more messages to load` is shown and no request is sent

#### Scenario: Page size of a jump to date
- **WHEN** a jump to date loads older history
- **THEN** each request has `limit=100`

## ADDED Requirements

### Requirement: Jump to date
`j` in a room buffer, and `j` "Jump to date" in the "Navigate" group of the room menu, SHALL read a date (typed, relative such as `-2w`, or picked in a calendar driven from the keyboard), ignore any time in it, and show `Looking up <date>...`, `<date>` being `YYYY-MM-DD`. It SHALL then `GET /_matrix/client/v1/rooms/<r>/timestamp_to_event` with `dir=f` and `ts` the milliseconds of midnight starting that day, in the time zone messages are shown in.

#### Scenario: Request
- **GIVEN** messages are shown in UTC
- **WHEN** the user presses `j` in the room `!r:s` and enters `2026-11-03`
- **THEN** a `GET /_matrix/client/v1/rooms/%21r%3As/timestamp_to_event` is sent with `ts=1793664000000` and `dir=f`

#### Scenario: Time ignored
- **WHEN** the user enters `2026-11-03 15:30`
- **THEN** the request has the `ts` of midnight starting 3 November 2026

#### Scenario: Menu entry
- **WHEN** the user opens the room menu
- **THEN** its "Navigate" group has `j` "Jump to date"

### Requirement: Jump to a future date
A date after today SHALL be refused with `That date is in the future`, sending no request and leaving point where it was. Today SHALL be accepted.

#### Scenario: Future date
- **WHEN** today is 24 December 2026 and the user enters `2026-12-25`
- **THEN** `That date is in the future` is shown and no request is sent

### Requirement: Jump to date fallback
When the `dir=f` request fails with `M_NOT_FOUND`, the client SHALL send the same request once with `dir=b` and, when it succeeds, show `No messages after <date>; showing the latest before it` after moving. When that one fails with `M_NOT_FOUND` too, it SHALL show `No messages found near <date>` and leave point where it was.

#### Scenario: Date after the last message
- **WHEN** the `dir=f` request fails with `M_NOT_FOUND` and the `dir=b` request returns `$last`
- **THEN** point moves to `$last` and `No messages after <date>; showing the latest before it` is shown

#### Scenario: No message in either direction
- **WHEN** both requests fail with `M_NOT_FOUND`
- **THEN** `No messages found near <date>` is shown, no third request is sent and point does not move

### Requirement: Moving to the found event
Before moving, the client SHALL set the mark at point, so `C-u C-SPC` returns there. When the found event is already loaded, point SHALL move to it without another request, as in "Point after a message jump". The client SHALL then show `Jumped to <date>`, or `Jumped to <date> (first message on YYYY-MM-DD HH:MM)` when the event is on another day than the date entered.

#### Scenario: Event already loaded
- **WHEN** the returned event `$e` is loaded and shown
- **THEN** no history request is sent, point is on the first content character of the header line of `$e`, the mark is where point was, and `Jumped to <date>` is shown

#### Scenario: First message after a quiet weekend
- **WHEN** the user enters `2026-11-07` and the returned event is from 9 November 2026 at 08:15
- **THEN** `Jumped to 2026-11-07 (first message on 2026-11-09 08:15)` is shown

### Requirement: Loading history to reach the found event
Until event context loading (#321) is available, a found event that is not loaded SHALL be reached by loading older history, without asking, until the event is loaded, the oldest loaded message is older than the event, or history ends, showing `Loading more messages...`. A failed page SHALL show `Error loading more messages: <e>` and stop. When the room buffer is killed meanwhile, nothing more SHALL happen.

#### Scenario: Older event
- **WHEN** the returned event is older than every loaded message and is reached after three pages
- **THEN** exactly three history requests are sent, with no question, and point moves to the event

#### Scenario: History ends first
- **WHEN** history ends before the event is loaded
- **THEN** loading stops and point is placed as in "Found event not shown"

#### Scenario: Page fails
- **WHEN** a history page fails with `M_LIMIT_EXCEEDED`
- **THEN** `Error loading more messages: ` and the error are shown and no further page is requested

### Requirement: Found event not shown
When the found event is not a message the room buffer shows (a state event, a reaction, a redaction, a thread reply, or an event history did not bring), point SHALL move to the first shown message whose time is at or after the event's time, or, when there is none, to the last shown message. The jump SHALL NOT fail for this reason.

#### Scenario: Reaction returned
- **WHEN** the returned event is a reaction at 10:00, and the shown messages around it are at 09:58 and 10:03
- **THEN** point is on the message of 10:03

#### Scenario: Thread reply returned
- **WHEN** the returned event is a thread reply newer than every shown message
- **THEN** point is on the last shown message

### Requirement: Jump to date from a thread buffer
In a thread buffer, `j` SHALL run the jump in the room buffer of the same room, selecting it (and opening it when it is not open), since the request does not know threads.

#### Scenario: Thread buffer
- **WHEN** the user presses `j` in a thread buffer of `!r:s` and enters a date
- **THEN** the room buffer of `!r:s` is selected and point moves there

### Requirement: Jump to date errors
A failure with `M_UNRECOGNIZED`, or a 404 or 405 without the `M_NOT_FOUND` errcode, SHALL show `This server does not support jumping to a date`. Any other failure, including `M_FORBIDDEN` for history the user cannot see, SHALL show `Error jumping to date: <e>`. After an error no further request SHALL be sent and point SHALL not move.

#### Scenario: Server without the endpoint
- **WHEN** the request fails with status 404 and errcode `M_UNRECOGNIZED`
- **THEN** `This server does not support jumping to a date` is shown and no `dir=b` request is sent

#### Scenario: History not visible
- **WHEN** the request fails with `M_FORBIDDEN`
- **THEN** `Error jumping to date: ` and the error are shown and no other request is sent
