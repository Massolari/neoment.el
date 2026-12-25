# Spec Delta

## ADDED Requirements

### Requirement: Go to an event
Going to an event of a joined room SHALL select its room buffer, opening it when needed and waiting for its first history page as a jump to a pinned message does. When the buffer shows the event, point SHALL move to it with no request. Otherwise the client SHALL load the timeline window around the event and show it in the room buffer with point on the event. A window that arrives after the user went to another event, returned to the live timeline or sent a message from the room SHALL be ignored.

#### Scenario: Late window after returning to live
- **WHEN** the user goes to `$old`, presses `.` before its window arrives, and the window then arrives
- **THEN** the room buffer still shows the live timeline

#### Scenario: Event shown
- **WHEN** the room buffer shows `$e` and the user goes to `$e`
- **THEN** no request is sent, point is on the first content character of the header line of `$e`, and the mark is where point was

#### Scenario: Event not loaded
- **WHEN** the user goes to `$old`, which the room has not loaded
- **THEN** one `GET /_matrix/client/v3/rooms/<r>/context/%24old` is sent, and point is on `$old` in the room buffer once it arrives

#### Scenario: From a thread buffer
- **WHEN** the user goes to a main-timeline event from a thread buffer
- **THEN** the room buffer of the same room is selected and point moves there

### Requirement: Context request
The window request SHALL be `GET /rooms/<r>/context/<event>` with `limit=20` and `filter={"lazy_load_members":true}`. Its `events_before` (newest first), `event` and `events_after` SHALL be applied in timeline order as history, after its `state` applied as a state block, so that last activity, unread counts and the current room state do not change.

#### Scenario: Window order
- **WHEN** the response has `events_before` `[$b2, $b1]`, `event` `$e` and `events_after` `[$a1]`
- **THEN** the room buffer shows `$b1`, `$b2`, `$e`, `$a1` in that order

#### Scenario: Old state ignored
- **WHEN** the window's `state` has an `m.room.name` of `Old name` while the room is now named `New name`
- **THEN** the header line still says `New name`, and a member name from that `state` names the sender of a window message that has no newer name

#### Scenario: No unread change
- **WHEN** a window is loaded in a room that has no unread messages
- **THEN** the room stays read and its last activity does not change

### Requirement: Detached view
While the room buffer shows a window loaded around an event that does not reach the live end, the buffer SHALL show only the messages of that window, as one contiguous run. Messages received by sync meanwhile SHALL NOT be shown there. Thread buffers SHALL show their whole thread whatever the room buffer shows.

#### Scenario: Live messages hidden
- **WHEN** the room buffer shows a window from last month and a new message arrives by sync
- **THEN** the room buffer does not show the new message and point does not move

#### Scenario: Thread buffer unchanged
- **WHEN** a thread buffer of the room is open and the room buffer switches to a window
- **THEN** the thread buffer still shows its root and replies

### Requirement: Detached view header
While detached, the header line of the room buffer SHALL end with ` [older messages; <key> for the latest]`, `<key>` being the current binding of `neoment-room-goto-live` in `neoment-room-mode-map`.

#### Scenario: Default key
- **WHEN** the room buffer of `dev` shows a window
- **THEN** its header line reads `dev [older messages; . for the latest]`, with the topic in between when the room has one

#### Scenario: Rebound key
- **GIVEN** the user bound `neoment-room-goto-live` to `C-c l` and unbound `.`
- **WHEN** the room buffer shows a window
- **THEN** the header line names `C-c l`

### Requirement: Newer messages line
The last line of a detached view SHALL be `Newer messages are not shown. Press RET here or <newer> to load them, or <live> for the latest.`, the keys being the current bindings of `neoment-room-load-newer` and `neoment-room-goto-live`. `RET` on it SHALL load newer messages. It SHALL NOT be copied with messages nor count as a message.

#### Scenario: RET on the line
- **WHEN** point is on the newer messages line and the user presses `RET`
- **THEN** the next newer page of the window is loaded, as with `>`

#### Scenario: Not in the live view
- **WHEN** the room buffer shows the live timeline
- **THEN** no newer messages line is shown

### Requirement: Tail lines in a detached view
A detached view SHALL NOT show the typing line, local echoes or missing messages lines. The tombstone, predecessor, read-only and cannot-post notices SHALL be shown as in the live view, the predecessor line only when the window reaches the start of the room.

#### Scenario: Typing hidden
- **WHEN** someone types in the room while the room buffer shows a window
- **THEN** no typing line is shown, and it is shown again after returning to the live timeline

#### Scenario: Window at the room's start
- **WHEN** a window of an upgraded room is paged back to the room's first event
- **THEN** the predecessor line is shown above it

### Requirement: Forward pagination
Loading newer messages in a detached view SHALL `GET /rooms/<r>/messages?dir=f&limit=20&from=<the window's forward token>` and add the page below the window, as history. A present `end` SHALL become the forward token. An empty chunk with an `end` other than the token sent SHALL fetch the next page automatically. Messages: `Loading newer messages...`, then `Messages loaded` or `Error loading newer messages: <e>`.

#### Scenario: One page newer
- **WHEN** the user presses `>` in a detached view and the response has 20 events and an `end`
- **THEN** the 20 messages are shown below the window, point does not move, and the next `>` sends `from=<end>`

#### Scenario: Page fails
- **WHEN** the forward request fails with `M_LIMIT_EXCEEDED`
- **THEN** `Error loading newer messages: ` and the error are shown and the window does not change

#### Scenario: Already loading
- **WHEN** the user presses `>` again before the previous forward page arrives
- **THEN** `Already loading` is shown and no second request is sent

### Requirement: Joining the live timeline
A window SHALL join the live timeline when a page of the window brings an event the live timeline holds, when a forward page has no `end` (or an empty chunk whose `end` is the token sent), or when sync, a missing messages page or a live history page brings an event of the window. The room buffer SHALL then show the live timeline, with point and window start on the same text.

#### Scenario: Forward page reaches the live end
- **WHEN** point is on `$m` in a detached view and a forward page arrives without `end`
- **THEN** the buffer shows the live timeline, including the newest messages, the header line no longer mentions older messages, and point is still on `$m`

#### Scenario: Window loaded next to live messages
- **WHEN** the window around `$e` contains `$x`, which the live timeline already holds
- **THEN** the room buffer shows the live timeline with point on `$e`, and no newer messages line is shown

#### Scenario: Missing messages page reaches the window
- **WHEN** a missing messages page of a gap brings an event of the window
- **THEN** the room buffer shows the live timeline, point on the same message, and the gap's line stays above the oldest message loaded after the gap

### Requirement: Return to the live timeline
Returning to the live timeline SHALL show it in the room buffer with point at the end, set the mark on the message point was on when the window was opened when that message is shown, and drop the window. In the live view it SHALL only move point to the end.

#### Scenario: Return after a jump
- **WHEN** the user went from reply `$r` to its unloaded parent with `R`, then presses `.`
- **THEN** the buffer shows the newest messages with point at the end, and `C-u C-SPC` moves to `$r`

#### Scenario: Already live
- **WHEN** the user presses `.` in the live view
- **THEN** point moves to the end of the buffer and nothing is requested

### Requirement: Dropping a window
When a window is dropped (return to live, a jump to another window, room buffer killed, room untracked or client reset), the messages only the window holds SHALL be forgotten, so the room's memory does not grow and loading them again shows them again. A message of an open thread buffer SHALL stay, shown only there, with the window's reactions and edits of it, which SHALL NOT count as live. Reply quotes of shown messages SHALL keep their text.

#### Scenario: Window forgotten
- **WHEN** the user returns to the live timeline from a window around `$old`
- **THEN** the room no longer holds `$old`, and going to `$old` again sends a new context request and shows it

#### Scenario: Message also live
- **WHEN** a dropped window contained `$x`, which the live timeline also holds
- **THEN** `$x` is still shown in the live view

#### Scenario: Reaction on a thread root that stays
- **WHEN** a window holds the root `$root` of an open thread buffer and a reaction `$rx` on it, the window is dropped, and a window around `$w9` holding `$rx` and `$root` is loaded
- **THEN** the room buffer shows the window around `$w9`, not the live timeline

#### Scenario: Reaction kept for later
- **WHEN** a reaction received by sync targets `$old` of a window, the window is dropped, and `$old` is loaded again
- **THEN** `$old` shows the reaction again

#### Scenario: Second jump
- **WHEN** the room buffer shows a window around `$a` and the user goes to the unloaded `$b`
- **THEN** the window of `$a` is dropped and the buffer shows the window of `$b`

### Requirement: No automatic read marking in a detached view
While the room buffer shows a window, entering the buffer and updates while it is visible SHALL NOT send read markers nor clear the marked unread flag. `m` SHALL still set the read marker on the message at point. Thread buffers SHALL keep their threaded read receipts.

#### Scenario: Enter an unread room in a window
- **WHEN** a new message arrives by sync while the user reads a window of the room
- **THEN** no read markers are sent and the room stays unread in the room list

#### Scenario: Back to live
- **WHEN** the user returns to the live timeline in the selected window
- **THEN** read markers are sent as in "Automatic read marking"

### Requirement: Unread marker and receipts in a detached view
In a detached view, the unread marker SHALL be shown only when the fully read event is in the window, and a read receipt line only when its event is in the window.

#### Scenario: Receipt newer than the window
- **WHEN** Bob's read receipt is on a message newer than the window
- **THEN** the detached view shows no receipt line for Bob

#### Scenario: Marker inside the window
- **WHEN** the fully read event is in the window and followed by window messages
- **THEN** the unread marker is right after it

### Requirement: Sending from a detached view
Composing from a detached view SHALL send to the room as usual. When a message that is not in a thread is sent, the room buffer SHALL return to the live timeline with point at the end, where its local echo is shown. A sticker that is not in a thread SHALL return there too when it is sent, and shows once sync delivers it. Edits, reactions, redactions and thread messages SHALL NOT change the view.

#### Scenario: Message sent
- **WHEN** the user composes a message with `RET` in a detached view and sends it
- **THEN** the room buffer shows the live timeline with the echo at the end and point after it

#### Scenario: Sticker sent
- **WHEN** the user sends a sticker that is not in a thread from a detached view
- **THEN** the room buffer shows the live timeline with point at the end

#### Scenario: Reaction
- **WHEN** the user reacts to a window message
- **THEN** the buffer still shows the window

### Requirement: Event in a thread
When the event to go to is a thread reply, known or only learned from the window response, its thread buffer SHALL open with point on it, as for a pinned thread reply, and the room buffer SHALL keep its view.

#### Scenario: Reply learned from the window
- **WHEN** the user goes to the unloaded `$t` and the context response shows `$t` is a reply in thread `$root`
- **THEN** the thread buffer of `$root` opens with point on `$t` and the room buffer does not switch to the window

### Requirement: Event not shown in the window
When the event is not a message the window shows (a reaction, a redaction or a hidden state event), point SHALL move as in "Found event not shown", within the window. A redacted message or a state notice SHALL be gone to like any other message.

#### Scenario: Reaction
- **WHEN** the user goes to a reaction at 10:00, and the window messages around it are at 09:58 and 10:03
- **THEN** point is on the message of 10:03

### Requirement: Event not found
When the context request fails with `M_NOT_FOUND` or `M_FORBIDDEN`, the client SHALL show `The message could not be found or you cannot see it`. Any other failure SHALL show `Error loading the message: <e>`. After a failure the room buffer, its view and point SHALL not change.

#### Scenario: Event not visible
- **WHEN** the context request fails with status 404 and `M_NOT_FOUND`
- **THEN** `The message could not be found or you cannot see it` is shown and the buffer still shows what it showed

#### Scenario: Room buffer killed meanwhile
- **WHEN** the room buffer is killed before the context response arrives
- **THEN** nothing is shown and the room holds none of its events

### Requirement: Fetching the window of the found event
A jump to date whose found event is not shown SHALL reach it with a context request, as in "Go to an event", and then place point as in "Moving to the found event". A failed context request SHALL show `Error jumping to date: <e>` and leave point where it was. When the room buffer is killed meanwhile, including while the `timestamp_to_event` answer is pending, nothing more SHALL happen.

#### Scenario: Older event
- **WHEN** the returned event is older than every loaded message
- **THEN** exactly one context request and no history request is sent, and point moves to the event in the window

#### Scenario: Buffer killed during the lookup
- **WHEN** the room buffer is killed before the `timestamp_to_event` answer arrives
- **THEN** no error and no message are shown and no further request is sent

#### Scenario: Context fails
- **WHEN** the context request fails with `M_LIMIT_EXCEEDED`
- **THEN** `Error jumping to date: ` and the error are shown and point does not move

## MODIFIED Requirements

### Requirement: History pagination
Loading history SHALL `GET /rooms/<r>/messages?limit=20&dir=b&from=<token>` for the timeline the buffer shows: the `prev_batch` or sync token live, the window's backward token detached. A present `end` sets that token, a missing one `End`. An empty chunk with `end` SHALL fetch the next page. Messages: `Loading more messages...`, then `Messages loaded` or `Error loading more messages: <e>`. At `End`: `No more messages to load`.

#### Scenario: Start of history
- **WHEN** the user loads more and `prev_batch` is `End`
- **THEN** `No more messages to load` is shown and no request is sent

#### Scenario: Page size of a jump to date
- **WHEN** a jump to date finds an event that is not loaded
- **THEN** no history page is requested for it; one context request is sent instead

#### Scenario: Older messages of a window
- **WHEN** the user presses `P` in a detached view whose backward token is `t1`
- **THEN** the request has `from=t1`, the page is shown above the window, and the live timeline's `prev_batch` does not change

#### Scenario: Start of the room in a window
- **WHEN** a backward page of a window has no `end`
- **THEN** the next `P` shows `No more messages to load` and sends no request

### Requirement: Jump to date mark
The mark SHALL be set where point was in the room buffer when the jump started, on the same message text even when the user moved point while waiting, so `C-u C-SPC` returns there. When the jump shows a window, that message is not shown: the mark SHALL be set on it when the user returns to the live timeline.

#### Scenario: Point moved while loading
- **WHEN** the found event is loaded and shown and the user moves point before the `timestamp_to_event` answer arrives
- **THEN** after the move the mark is where point was when `j` was pressed

#### Scenario: Back from a window
- **WHEN** the jump showed a window and the user presses `.`
- **THEN** `C-u C-SPC` moves to the message point was on when `j` was pressed

## REMOVED Requirements

### Requirement: Loading history to reach the found event
**Reason**: Paging back from the live end is replaced by one context request around the found event (issue #321), as the requirement itself anticipated.
**Migration**: See "Fetching the window of the found event". `P` and `>` page the window from there.
