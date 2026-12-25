# message-search Specification

## Purpose

Lets the user find messages of the whole history of a room, or of all joined rooms, with the homeserver's search, browse them in a results buffer and jump to one, all from the keyboard.

## Requirements

### Requirement: Message search command
`neoment-search` SHALL read a term in the minibuffer, with a history of its own, and show the results for it. Run in the buffer of a joined room or of one of its threads it SHALL search that room; with a prefix argument, or anywhere else, all joined rooms. The term SHALL be trimmed. Without an active session it SHALL show `Not logged in` and ask nothing.

#### Scenario: In a room buffer
- **WHEN** the user runs the command in the buffer of `!r:s` and enters `lunch`
- **THEN** `lunch` is searched in `!r:s` only

#### Scenario: In a thread buffer
- **WHEN** the user runs the command in a thread buffer of `!r:s`
- **THEN** the search covers `!r:s`

#### Scenario: Prefix argument
- **WHEN** the user runs the command with `C-u` in a room buffer
- **THEN** all joined rooms are searched

#### Scenario: Elsewhere
- **WHEN** the user runs the command in the room list, a room preview or a buffer that is not Neoment's
- **THEN** all joined rooms are searched

#### Scenario: Blank term
- **WHEN** the user enters an empty term or only spaces
- **THEN** `Enter a search term` is shown, no request is sent and no buffer is created or changed

#### Scenario: Logged out
- **WHEN** the user runs the command without a session
- **THEN** `Not logged in` is shown and no term is asked

### Requirement: Message search entry points
`neoment-search` SHALL be autoloaded and reachable from `/` in room and thread buffers and in their command menu (Navigate group), from `g` in the Rooms column of `neoment-menu`, both labelled `Search messages`, and from the `neoment-command` subcommand `search`.

#### Scenario: Room key
- **WHEN** the user presses `/` or `M /` in a room buffer
- **THEN** a search term is asked for a search of that room

#### Scenario: Global menu
- **WHEN** the user opens `neoment-menu` and presses `g`
- **THEN** `neoment-search` runs

#### Scenario: Subcommand
- **WHEN** the user picks `search` in `neoment-command`
- **THEN** `neoment-search` runs

### Requirement: Search request
A search SHALL send `POST /_matrix/client/v3/search` with `search_categories.room_events` holding `search_term`, `order_by` (`recent` or `rank`), an `event_context` of one event before and one after with `include_profile` true, and a `filter` with `limit` (`neoment-search-page-size`, default 20). For one room the filter SHALL also have `rooms` with its id. `keys` SHALL be left out.

#### Scenario: One room
- **WHEN** `lunch` is searched in `!r:s` newest first
- **THEN** the body has `search_term` `lunch`, `order_by` `recent`, and `filter` `{"limit": 20, "rooms": ["!r:s"]}`

#### Scenario: All rooms
- **WHEN** `lunch` is searched in all rooms
- **THEN** `filter` has no `rooms`

### Requirement: Search results buffer
Results SHALL be shown in `*neoment: search <room name>*` or `*neoment: search all rooms*`, in the window where rooms open (next to the room list, never replacing it). Each scope SHALL have its own buffer, reused by later searches of that scope. A new search SHALL start in the order `neoment-search-order` gives (`recent`, the default, or `rank`).

#### Scenario: Search the same room again
- **WHEN** the results buffer of `!r:s` exists and the user searches `!r:s` again
- **THEN** the same buffer shows the new results

#### Scenario: Two rooms with the same name
- **WHEN** the user searches two rooms that are both named `General`
- **THEN** each room has its own results buffer

#### Scenario: From the room list
- **WHEN** the user searches with the room list selected
- **THEN** the results open in another window and the room list stays

### Requirement: Search header line
The header line SHALL show the quoted term, the room name or `all rooms`, `newest first` or `most relevant first`, and, once the server gave a count, `about N results` (`about 1 result`), separated by ` — `. It SHALL change as soon as a new search starts, and SHALL show the term as typed, whatever characters it holds.

#### Scenario: Header with a count
- **WHEN** `lunch` was searched in the room `General` and the server counts 42 matches
- **THEN** the header line is `"lunch" — General — newest first — about 42 results`

#### Scenario: Invalid count
- **WHEN** the response has no `count`, or one that is not a non-negative integer
- **THEN** the header line has no results part

#### Scenario: Percent sign
- **WHEN** the user searches `50%b`
- **THEN** the header line shows `"50%b"`

### Requirement: Result line
Each result SHALL be one unbroken line `TIME  SENDER: BODY`, in the order the server returns them, with TIME as `YYYY-MM-DD HH:MM` in `neoment-room-time-zone` and BODY as the timeline styles it, with line breaks as spaces. SENDER SHALL be the name in the result's profile information, else the known name in the room, else the user id. `ROOM  ` SHALL come before SENDER when all rooms are searched or the result is from another room than the searched one.

#### Scenario: Result of a room search
- **WHEN** Alice's message `Lunch at noon?` is a result of a search in its room
- **THEN** its line is `2026-12-23 10:15  Alice: Lunch at noon?`

#### Scenario: Result of a search in all rooms
- **WHEN** the same message, of the room `General`, is a result of a search in all rooms
- **THEN** its line is `2026-12-23 10:15  General  Alice: Lunch at noon?`

#### Scenario: Result from the predecessor of an upgraded room
- **WHEN** a search in the upgraded room `!new:s` returns a message of its predecessor `!old:s`
- **THEN** its line shows the name of `!old:s`

#### Scenario: Sender without profile information
- **WHEN** a result has no profile information for its sender, and no name is known for them
- **THEN** its line shows the sender's user id

#### Scenario: Several lines and a spoiler
- **WHEN** a result's text has several lines and a spoiler
- **THEN** it is shown on one line and the spoiler's content stays hidden

#### Scenario: Edited message
- **WHEN** a result comes with a valid bundled edit
- **THEN** its line shows the edited text

### Requirement: Match highlighting
In a result's BODY, every occurrence of the search term and of the `highlights` the server returned SHALL have a highlight face, ignoring case. Other lines SHALL NOT be highlighted.

#### Scenario: Highlighted words
- **WHEN** the term is `lunch` and the server returns the highlight `lunches`
- **THEN** `Lunch` and `lunches` are highlighted in the results' text

#### Scenario: Special characters in the term
- **WHEN** the term is `a.b*`
- **THEN** only the literal text `a.b*` is highlighted for it

#### Scenario: Capital letter with a long lower case
- **WHEN** the term is `İstanbul`
- **THEN** `İstanbul` is highlighted

### Requirement: Result context lines
Under a result, the event before it SHALL be shown as `  ↑ SENDER: BODY` and the one after it as `  ↓ SENDER: BODY`, in the comment face, on one line cut to 80 visible columns with `…`: markup hidden by `neoment-room-hide-markup` SHALL NOT count. A context event that is an edit, or that is neither redacted nor has a string `body`, SHALL be left out. These lines belong to the result: the result keys work on them.

#### Scenario: Both context events
- **WHEN** a result has `hi` by Bob before it and `ok` by Carol after it
- **THEN** its line is followed by `  ↑ Bob: hi` and `  ↓ Carol: ok`

#### Scenario: Context event with a link
- **WHEN** the text before the result has a link with a long URL, markup is hidden and the visible text fits
- **THEN** the whole visible text is shown, without `…`

#### Scenario: Context event without text
- **WHEN** the event before the result is a membership event
- **THEN** no `↑` line is shown

#### Scenario: Key on a context line
- **WHEN** point is on the `↑` line of a result and the user presses `RET`
- **THEN** Neoment jumps to that result

### Requirement: Results left out
A result SHALL be left out when it is an edit, when it is neither redacted nor has a string `body`, when its event id, room id or sender is not a string or its timestamp is not a number, or when it is already listed. A redacted result SHALL show the timeline's redaction text. A malformed result SHALL NOT keep the others from being shown.

#### Scenario: Edit event
- **WHEN** the results hold `$m` and an edit of `$m`
- **THEN** only `$m` is listed

#### Scenario: Room name change
- **WHEN** a result is an `m.room.name` event
- **THEN** it is not listed

#### Scenario: Redacted result
- **WHEN** a result was redacted by its sender
- **THEN** its line shows `[Redacted]` as its text

#### Scenario: Malformed result
- **WHEN** one of three results is a number and another has a string as `content`
- **THEN** the third is listed and no error occurs

### Requirement: No results
When a search has nothing to list and the server gave no next page, the buffer SHALL show `No messages match "<term>"` and, under it, `Encrypted messages can't be searched`.

#### Scenario: Nothing found
- **WHEN** the first response has empty `results` and no `next_batch`
- **THEN** both lines are shown and there is no `Load more…` line

### Requirement: Search paging
When the latest response has a non-empty string `next_batch`, the buffer SHALL end with `Load more…`. `RET` on that line, or `+` anywhere, SHALL send the same body with that token as the `next_batch` query parameter and add the results at the end. Each key press SHALL send at most one request, and nothing SHALL load by itself. Without a next page, `+` SHALL show `No more results to load`; during a request, `Already loading`.

#### Scenario: Load more
- **WHEN** the first page has `next_batch` `t1` and the user presses `+`
- **THEN** the request has the query parameter `next_batch=t1` and its results are added after the listed ones

#### Scenario: Order changed in the options meanwhile
- **WHEN** a further page is requested
- **THEN** the body has the term, scope, order and context settings of the search being paged

#### Scenario: Last page
- **WHEN** a page arrives without `next_batch`
- **THEN** the `Load more…` line is gone

### Requirement: Pages with nothing to list
A page whose results are all left out, or that has none, SHALL NOT end the search while the server gives a `next_batch`: the `Load more…` line SHALL stay. When nothing is listed yet, `No messages to show so far` SHALL stand above it. When a further page adds nothing, `No more results on this page` SHALL be shown.

#### Scenario: First page holds only edits
- **WHEN** every result of the first page is an edit and `next_batch` is `t1`
- **THEN** the buffer shows `No messages to show so far` and `Load more…`, and not `No messages match`

#### Scenario: Empty further page with a token
- **WHEN** a further page has no results and `next_batch` `t2`
- **THEN** `No more results on this page` is shown, `Load more…` stays, and no other request is sent by itself

#### Scenario: Nothing in any page
- **WHEN** nothing is listed and a further page has nothing to list and no `next_batch`
- **THEN** the buffer shows `No messages match "<term>"`

### Requirement: Search loading indicator
While a search request is in flight the buffer SHALL end with `Loading…`, in place of `Load more…`. Results already listed SHALL stay and keep working until the response of a new search replaces them.

#### Scenario: New search loading
- **WHEN** the user searches again in the buffer and the response has not arrived
- **THEN** the previous results are listed, the last line is `Loading…` and the header line shows the new term

### Requirement: Point across result renders
Loading more SHALL keep point on its line, so from the `Load more…` line it ends on the first result added. When a first page replaces the results, point SHALL go to the result it was on when that one is still listed, else to the first line. The point of a window showing the buffer is the one kept.

#### Scenario: Load more from a result
- **WHEN** point is on the second line of a result and the user presses `+`
- **THEN** point is on that same line while loading and after the page arrives

#### Scenario: Load more from its line
- **WHEN** the user presses `RET` on `Load more…` and results arrive
- **THEN** point is on the first of them

#### Scenario: Search again
- **WHEN** the user presses `g` with point on `$b` and `$b` is still a result
- **THEN** point is on `$b`

### Requirement: Move between results
`n` and `p` SHALL move point to the start of the next and previous result, over context lines, `n` going from the last result to the `Load more…` line when there is one. From a context line `p` SHALL go to its own result. When there is none, `No more results in this direction` SHALL be shown and point SHALL stay.

#### Scenario: Next result
- **WHEN** point is on a result with two context lines and the user presses `n`
- **THEN** point is at the start of the next result

#### Scenario: Reach Load more
- **WHEN** point is on the last result, there is a next page, and the user presses `n`
- **THEN** point is on `Load more…`

### Requirement: Change the search
In the results buffer, `s` SHALL read a new term for the same scope and order, `o` SHALL switch between newest first and most relevant first, and `g` SHALL run the search again. Each SHALL request the first page again. A blank term SHALL be refused as by the search command.

#### Scenario: Switch the order
- **WHEN** the user presses `o` in results shown newest first, with two pages loaded
- **THEN** one request with `order_by` `rank` and no `next_batch` is sent, and its results replace the listed ones

#### Scenario: New term
- **WHEN** the user presses `s` and enters `dinner` in the results of `!r:s`
- **THEN** `dinner` is searched in `!r:s` and shown in the same buffer

### Requirement: Switch the scope
`a` SHALL run the same term and order in the other scope and show its results buffer: all rooms from a room's results, and, from the results of all rooms, the room that search was started from. When it was not started from a room, `This search was not started from a room` SHALL be shown and nothing sent.

#### Scenario: Room to all rooms and back
- **WHEN** the user presses `a` in the results of `lunch` in `!r:s`, then `a` again
- **THEN** `lunch` is searched in all rooms, then in `!r:s`, each in its own buffer

#### Scenario: Started with the prefix argument
- **WHEN** the user searched all rooms with `C-u /` in the buffer of `!r:s` and presses `a`
- **THEN** `!r:s` is searched

#### Scenario: Not started from a room
- **WHEN** the user searched from the room list and presses `a`
- **THEN** `This search was not started from a room` is shown and no request is sent

### Requirement: Jump to a result
`RET` on a result SHALL open its room, or select the window showing it, and once the room shows its messages move point to the message, pushing the mark and showing `Found message`. A thread reply SHALL open in its thread buffer, with point on it. An edited message is found by its original event. A room buffer that had to be opened SHALL be searched only after its first history page arrives, or at once when the room was already tracked with a history token.

#### Scenario: Loaded message
- **WHEN** the user presses `RET` on a result whose message the open room buffer shows
- **THEN** the room buffer is selected and point is on the message

#### Scenario: Room not open yet
- **WHEN** the room of the result has no room or thread buffer
- **THEN** the room buffer opens, one history page is requested, and point moves to the message after it arrives if it holds it

#### Scenario: Thread reply in a room not open yet
- **WHEN** the result is a reply in thread `$root` and its room has no room or thread buffer
- **THEN** the room buffer opens and loads its first page, and then the thread of `$root` opens with point on the reply once `$root` is loaded

#### Scenario: Main timeline reply
- **WHEN** the result replies to another message outside any thread
- **THEN** point moves to the result itself in the room buffer, not to the message it quotes

#### Scenario: First page fails
- **WHEN** the room buffer has to be opened and its first history page fails
- **THEN** the load error is shown and nothing is asked, and `RET` on the result again can load the history

#### Scenario: Room buffer killed while loading
- **WHEN** the room buffer is killed before its first page arrives
- **THEN** `The room buffer was closed before the message was reached` is shown and no buffer opens

#### Scenario: Room buffer killed and reopened while loading
- **WHEN** the room buffer opened by a jump is killed, the room is opened again, and the first page requested for the killed buffer arrives before the page of the new buffer
- **THEN** `The room buffer was closed before the message was reached` is shown, nothing is searched or asked in the new buffer, and the new buffer shows the room's newest messages once its own page arrives

#### Scenario: Room buffer killed and opened by another jump
- **WHEN** the room buffer opened by a jump to a result is killed, `RET` on another result of the room opens it again, and the page of the new buffer arrives before the first page requested for the killed buffer
- **THEN** point moves to the second result once its page arrives, and when the late page arrives `The room buffer was closed before the message was reached` is shown, point is not moved, nothing is asked and no request is sent

#### Scenario: Room still tracked by its thread buffer
- **WHEN** the room buffer was killed after loading history while a thread buffer of it stayed open, and the user presses `RET` on a result of that room
- **THEN** the room buffer opens showing its kept messages, no history page is requested, and point moves to the message at once if they hold it

### Requirement: Jump while history is loading
While the first history page of a room is loading, however the room was opened, another jump into it SHALL only show `Already loading`. When another window or the minibuffer is selected by the time a jump reaches the message, the window showing the message SHALL have its point on it. The selected window SHALL stay selected, except that a thread opens selected unless the minibuffer is selected.

#### Scenario: Another window selected meanwhile
- **WHEN** the user selects another window or the minibuffer before the history page with the message arrives
- **THEN** the room window shows the message with its point on it, and the selected window stays selected

#### Scenario: Jump while the room is opening
- **WHEN** the user presses `RET` on a result of a room whose first history page has not arrived
- **THEN** `Already loading` is shown, nothing is asked and no request is sent

#### Scenario: Thread reply reached while typing in the minibuffer
- **WHEN** the minibuffer is selected when the page that a thread reply was waiting for arrives
- **THEN** the thread opens with its point on the reply, and the minibuffer stays selected

### Requirement: Load history to reach a result
When the message, or for a thread reply its thread's root, is older than the loaded messages, Neoment SHALL ask once, naming its date, whether to load messages until it is reached, and on yes load history as for a pinned message. Every message shown SHALL name `message` in place of `pinned message`. No failure SHALL be silent.

#### Scenario: Older message
- **WHEN** the result is older than the loaded messages
- **THEN** `The message (2026-01-02 10:15) is older than the loaded messages. Load messages until it is reached?` is asked, and on yes history is loaded, with no further question, until point moves to it

#### Scenario: Declined
- **WHEN** the user answers no
- **THEN** no history is loaded and the room buffer stays selected

#### Scenario: Not in the timeline
- **WHEN** loading reaches messages older than the result without finding it
- **THEN** loading stops and `The message was not found in the room timeline` is shown

#### Scenario: Pinned messages unchanged
- **WHEN** the user jumps to a pinned message
- **THEN** every question and message still reads `pinned message`

### Requirement: Result of a room not joined
`RET` on a result whose room the user is not in, or no longer in, SHALL show `You are not in the room of this message`, open nothing and send nothing.

#### Scenario: Room left after the search
- **WHEN** the user leaves `!r:s` after the search and presses `RET` on a result of it
- **THEN** `You are not in the room of this message` is shown and no buffer opens

### Requirement: No result at point
`RET` and `V` on a line without a result SHALL show `No result under the cursor`, except `RET` on `Load more…`.

#### Scenario: Empty results
- **WHEN** the user presses `RET` on `No messages match "x"`
- **THEN** `No result under the cursor` is shown

### Requirement: Show the event of a result
`V` SHALL show the JSON of the event of the result at point, as the server returned it, in the same pop-up buffer as `V` in a room buffer.

#### Scenario: Event of a room not open
- **WHEN** the user presses `V` on the result `$m` of a room without a buffer
- **THEN** the JSON of `$m` is shown under the header `Event: $m`, and no room opens

### Requirement: Stale search responses
Each new search, order change and repeated search SHALL start a new load of its buffer. A response that is not of the buffer's latest load, or whose buffer was killed, SHALL be dropped: it changes nothing and shows no message.

#### Scenario: Older search answers late
- **WHEN** the user searches `a`, then `b` in the same buffer, and the response for `a` arrives last
- **THEN** the buffer lists the results of `b`

#### Scenario: Page of the previous order
- **WHEN** the user presses `+`, then `o` before the page arrives
- **THEN** the results of that page are never added

#### Scenario: Buffer killed
- **WHEN** the results buffer is killed while its request is in flight
- **THEN** no error occurs, no message is shown and no buffer is created

### Requirement: Search errors
A failed search SHALL show `Failed to search messages: <e>`, or `The server is rate limiting requests; try again later` for a 429 or `M_LIMIT_EXCEEDED`. A failed first page SHALL leave `Could not search; press g to try again` in place of the results. A failed further page SHALL keep the results and bring `Load more…` back. A successful response of an unexpected shape SHALL count as having no results.

#### Scenario: Rate limited
- **WHEN** the first page returns 429
- **THEN** the rate limit message is shown, the buffer shows `Could not search; press g to try again`, and `g` sends the search again

#### Scenario: Further page fails
- **WHEN** the request after `+` fails
- **THEN** the results stay, the buffer ends with `Load more…` and `+` requests the same page again

#### Scenario: Unexpected response
- **WHEN** the response is `{}`, or its `results` is a string
- **THEN** the buffer shows `No messages match "<term>"` and no error occurs

### Requirement: Server without search
When a first page fails with status 404, with `M_UNRECOGNIZED`, or with status 400 and `M_UNKNOWN`, `This server does not support message search` SHALL be shown, also in place of the results.

#### Scenario: Unknown endpoint
- **WHEN** the search returns 404 with `M_UNRECOGNIZED`
- **THEN** the buffer shows `This server does not support message search`

#### Scenario: Search disabled
- **WHEN** the search returns 400 with `M_UNKNOWN`
- **THEN** the buffer shows `This server does not support message search`

#### Scenario: Internal error
- **WHEN** the search returns 500 with `M_UNKNOWN` and error `Internal server error`
- **THEN** `Failed to search messages: Internal server error` is shown

### Requirement: Results buffers end with the session
`neoment-quit`, a logout and a change of account SHALL kill every search results buffer, and their requests in flight SHALL have no effect afterwards.

#### Scenario: Quit
- **WHEN** the user runs `neoment-quit` with results buffers open and a search in flight
- **THEN** the buffers are killed and none is created again

#### Scenario: Logout
- **WHEN** the user logs out with results buffers open
- **THEN** the buffers are killed
