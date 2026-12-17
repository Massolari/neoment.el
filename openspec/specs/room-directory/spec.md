# room-directory Specification

## Purpose

Lets the user discover rooms they do not know about by browsing and searching their own homeserver's public room directory, and open, join or knock on those rooms from it with the keyboard.

## Requirements

### Requirement: Room directory command
`neoment-room-directory` SHALL show `Not logged in` and do nothing when there is no active session. Otherwise it SHALL show the buffer `*neoment: room directory <server>*`, `<server>` being the user's server name, in the window where rooms open (next to the room list, never replacing it), and select that window.

#### Scenario: Logged out
- **WHEN** the user runs `neoment-room-directory` without a session
- **THEN** `Not logged in` is shown, no buffer is created and no request is sent

#### Scenario: Buffer name
- **WHEN** the user `@me:matrix.org` runs `neoment-room-directory`
- **THEN** the buffer `*neoment: room directory matrix.org*` is shown and selected

#### Scenario: From the room list
- **WHEN** the user presses `/` in the room list
- **THEN** the directory buffer is shown in another window and the room list window stays

### Requirement: Directory loads on open
A new directory buffer SHALL immediately request the first page of the popular rooms (no search term), without prompting, and list the rooms in the order the server returns them. When the directory buffer already exists, the command SHALL show it again and SHALL NOT create another buffer or send a request.

#### Scenario: First open
- **WHEN** the user opens the directory for the first time
- **THEN** one public rooms request without a search term is sent and its rooms are listed in response order

#### Scenario: Open again
- **WHEN** the directory buffer exists and the user runs `neoment-room-directory` again
- **THEN** the same buffer is shown, with its content unchanged, and no request is sent

### Requirement: Public rooms request
Directory requests SHALL be `POST /_matrix/client/v3/publicRooms` with the body `limit` 30, `since` set to the page token only for a following page, and `filter` with `room_types` `[null, "m.space"]` and `generic_search_term` only when the search term is non-empty. No `server` query parameter SHALL be sent.

#### Scenario: Popular rooms body
- **WHEN** the first page of the popular rooms is requested
- **THEN** the body is `{"limit":30,"filter":{"room_types":[null,"m.space"]}}`

#### Scenario: Search page body
- **WHEN** the second page of the search `emacs` is requested with the token `t1`
- **THEN** the body has `limit` 30, `since` `t1`, and a filter with `generic_search_term` `emacs` and `room_types` `[null,"m.space"]`

### Requirement: Directory header line
The buffer's header line SHALL be `<server> — "<term>"` while a search term is active and `<server> — popular rooms` otherwise. It SHALL change as soon as a new search starts.

#### Scenario: Popular rooms
- **WHEN** the directory of `matrix.org` shows the popular rooms
- **THEN** the header line is `matrix.org — popular rooms`

#### Scenario: Search
- **WHEN** the user searches `emacs`
- **THEN** the header line is `matrix.org — "emacs"`

### Requirement: Room line name
Each room SHALL be shown on one line labelled with its non-empty `name`, else its non-empty `canonical_alias`, else its `room_id`. When the room has a non-empty `canonical_alias` different from the label, the alias SHALL be shown before the label.

#### Scenario: Name and alias
- **WHEN** a room has `name` `Emacs` and `canonical_alias` `#emacs:matrix.org`
- **THEN** its line starts with `#emacs:matrix.org  Emacs`

#### Scenario: Alias only
- **WHEN** a room has no `name` and `canonical_alias` `#club:s`
- **THEN** its line shows `#club:s` once

#### Scenario: Neither name nor alias
- **WHEN** a room has an empty `name` and no `canonical_alias`
- **THEN** its line shows its `room_id`

### Requirement: Room line markers
A room line SHALL show `[joined]` when the user is a member of the room, `[invited]` when the user has a pending invite to it, `[space]` when its `room_type` is `m.space`, and `[knock]` when its `join_rule` is `knock` or `knock_restricted`. A line may show several markers.

#### Scenario: Joined space
- **WHEN** the user is a member of a listed room whose `room_type` is `m.space`
- **THEN** its line shows `[joined]` and `[space]`

#### Scenario: Invited
- **WHEN** the user has a pending invite to a listed room
- **THEN** its line shows `[invited]`

#### Scenario: Knock restricted
- **WHEN** a listed room has `join_rule` `knock_restricted`
- **THEN** its line shows `[knock]`

#### Scenario: Public room
- **WHEN** a listed room is public, not a space, and the user is neither a member nor invited
- **THEN** its line shows no marker

### Requirement: Room line member count
A room line SHALL show `num_joined_members` (0 when absent) shortened: below 1000 as the number, below one million in thousands with one decimal and the suffix `k`, otherwise in millions with one decimal and the suffix `M`. The decimal SHALL be truncated, not rounded, and a `.0` decimal SHALL be dropped.

#### Scenario: Shortened counts
- **WHEN** rooms have 999, 1234, 12345, 1000, 999999 and 1150000 members
- **THEN** their counts show `999`, `1.2k`, `12.3k`, `1k`, `999.9k` and `1.1M`

### Requirement: Room line topic
A room line SHALL end with the first line of `topic`, truncated with `…` so the whole line fits the width of the window showing the buffer (80 columns when it is not shown). A room without a topic, or with no room left for it, shows no topic.

#### Scenario: Long topic
- **WHEN** a room's topic is longer than the space left on its line
- **THEN** the topic is cut and ends with `…`, and the line is no wider than the window

#### Scenario: Multi-line topic
- **WHEN** a room's topic is `first\nsecond`
- **THEN** its line shows `first` and not `second`

### Requirement: Commands act on the room at point
Every room line SHALL carry the room's directory entry, so the directory commands act on the room of the line point is on. `RET` or `i` on a line without a room (for example the `Loading…` line or an empty-result line) SHALL show `No room under the cursor`.

#### Scenario: Details of the room at point
- **WHEN** point is on the line of `#emacs:matrix.org` and the user presses `i`
- **THEN** the details of `#emacs:matrix.org` are shown

#### Scenario: No room at point
- **WHEN** point is on the `Loading…` line and the user presses `RET`
- **THEN** `No room under the cursor` is shown and no request is sent

### Requirement: Directory search
`s` SHALL read a search term in the minibuffer, with a history of its own, and request the first page for that term; the results SHALL replace the buffer's rooms. An empty or blank term SHALL clear the search and request the popular rooms again.

#### Scenario: Search
- **WHEN** the user presses `s` and enters `emacs`
- **THEN** a request with `generic_search_term` `emacs` is sent and its rooms replace the listed ones

#### Scenario: Empty search returns to popular rooms
- **WHEN** a search for `emacs` is active and the user presses `s` and enters an empty term
- **THEN** a request without `generic_search_term` is sent, its rooms replace the listed ones and the header line shows `popular rooms`

#### Scenario: Search history
- **WHEN** the user searched `emacs` before and presses `s` again
- **THEN** `emacs` is available with the minibuffer history keys

### Requirement: Directory reload
`g` SHALL request the first page of the current search (or of the popular rooms) again and replace the buffer's rooms with the result.

#### Scenario: Reload a search
- **WHEN** the search `emacs` is active, two pages are shown, and the user presses `g`
- **THEN** one request for `emacs` without `since` is sent and only its rooms are listed

### Requirement: Empty directory results
When the first page of a search or of the popular rooms has no rooms, the buffer SHALL show the line `No rooms found`.

#### Scenario: Search without matches
- **WHEN** a search returns an empty `chunk`
- **THEN** the buffer shows `No rooms found` and no `Load more…` line

### Requirement: Directory paging
When the latest response has a non-empty `next_batch`, the buffer SHALL end with a `Load more…` line. `RET` on that line, or `+` anywhere in the buffer, SHALL request the next page with that token and add its rooms at the end, skipping rooms already listed. No page SHALL be requested without one of those keys. When there is no next page, `+` SHALL show `No more rooms to load`.

#### Scenario: Load more line shown
- **WHEN** the first page has `next_batch` `t1`
- **THEN** the buffer ends with `Load more…`

#### Scenario: Load more with plus
- **WHEN** point is on the first room and the user presses `+`
- **THEN** a request with `since` `t1` is sent, its rooms are added after the listed ones, and point stays on the first room

#### Scenario: Load more with RET
- **WHEN** point is on the `Load more…` line and the user presses `RET`
- **THEN** the next page is requested and added at the end

#### Scenario: Last page
- **WHEN** a page arrives without `next_batch`
- **THEN** the `Load more…` line is gone and `+` shows `No more rooms to load`

#### Scenario: Nothing loads by itself
- **WHEN** the first page has `next_batch` and the user moves point to the last room
- **THEN** no further request is sent

### Requirement: Loading indicator
While a directory request is in flight, the buffer SHALL show a `Loading…` line at its end (in place of the `Load more…` line for a page request), and the rooms already listed SHALL stay in the buffer and keep working. While a request is in flight, `+` SHALL show `Already loading` and send nothing.

#### Scenario: Page loading
- **WHEN** the user presses `+` and the response has not arrived
- **THEN** the last line is `Loading…`, the rooms above it still respond to `RET` and `i`, and another `+` shows `Already loading`

#### Scenario: Search loading
- **WHEN** the user searches and the response has not arrived
- **THEN** the previous rooms are still listed and the last line is `Loading…`

### Requirement: Point across directory renders
When the results of a first page replace the listed rooms, point SHALL move to the line of the room point was on when that room is in the new results, and to the first line otherwise. Adding a page SHALL NOT move point.

#### Scenario: Room still listed after reload
- **WHEN** point is on the line of `!b:s` and `g` returns results where `!b:s` is listed lower
- **THEN** point is on the line of `!b:s`

#### Scenario: Room gone after search
- **WHEN** point is on a room that the new search does not return
- **THEN** point is on the first line

### Requirement: Stale directory responses
Each search, reload and new directory buffer SHALL start a new load of the buffer. A response, of a first page or of a following page, whose load is not the latest load of its buffer, or whose buffer was killed, SHALL be dropped: it changes nothing and shows no message. A page token from an older load SHALL never add rooms to newer results.

#### Scenario: Older search answers late
- **WHEN** the user searches `a`, then searches `b` before `a` answers, and `b` answers first, then `a`
- **THEN** the buffer lists the rooms of `b` and the header line shows `"b"`

#### Scenario: Page of an old search
- **WHEN** the user presses `+` for the search `a`, then searches `b`, and the page of `a` arrives after `b` was rendered
- **THEN** no room of that page is added and the `Load more…` line, if any, belongs to `b`

#### Scenario: Buffer killed
- **WHEN** the directory buffer is killed before its response arrives
- **THEN** no error occurs and no message is shown

### Requirement: Directory errors
When a current directory request fails, `Failed to load the room directory: <e>` SHALL be shown, `<e>` being the readable error message. When its error code is `M_LIMIT_EXCEEDED`, `The server is rate limiting requests; try again later` SHALL be shown instead. A failed page request SHALL bring back the `Load more…` line so it can be retried; a failed first page SHALL leave the line `Could not load rooms; press g to try again` in place of the rooms.

#### Scenario: Server error
- **WHEN** the first page request returns 500 with error `Internal error`
- **THEN** `Failed to load the room directory: Internal error` is shown and the buffer shows `Could not load rooms; press g to try again`

#### Scenario: Rate limited
- **WHEN** a request returns 429 with `errcode` `M_LIMIT_EXCEEDED`
- **THEN** `The server is rate limiting requests; try again later` is shown

#### Scenario: Page fails
- **WHEN** a page request fails
- **THEN** the listed rooms stay and the buffer ends with `Load more…` again

### Requirement: Open a joined room or space
`RET` on a room the user is a member of SHALL open it next to the room list: a space (by `room_type` `m.space` or by the local room) in the space buffer, any other room in its room buffer. No request to join SHALL be sent.

#### Scenario: Joined room
- **WHEN** the user presses `RET` on a `[joined]` room
- **THEN** the room buffer of that room opens

#### Scenario: Joined space
- **WHEN** the user presses `RET` on a `[joined]` `[space]` line
- **THEN** the space buffer of that space opens

### Requirement: Answer an invite from the directory
`RET` on an `[invited]` room the user is not a member of SHALL ask the room list's invite question (`You have been invited to join the room: <name>` with Join, Reject and Cancel) and act on the answer as the room list does. On Join, an invited room whose `room_type` is `m.space` SHALL open as a space buffer, even before sync has its state.

#### Scenario: Accept invite
- **WHEN** the user presses `RET` on an `[invited]` room and picks Join
- **THEN** a join request for that room is sent and the room opens on success

#### Scenario: Accept invite to a space
- **WHEN** the user presses `RET` on an `[invited]` `[space]` line and picks Join
- **THEN** the space buffer of that space opens on success

### Requirement: Knock from the directory
`RET` on a `[knock]` room the user is neither a member of nor invited to SHALL show `You already knocked on <x>; waiting for a member to accept` when the user already knocked on it. Otherwise, for `join_rule` `knock`, it SHALL ask `This room requires knocking. Knock? ` and, on yes, `Reason (optional): `, then knock as `neoment-knock` does. `<x>` is the room's alias, else its id.

#### Scenario: Knock
- **WHEN** the user presses `RET` on a `knock` room with alias `#club:s`, answers yes and enters an empty reason
- **THEN** a knock request for `#club:s` is sent and `Knocked on #club:s; you'll be invited once a member accepts` is shown on success

#### Scenario: Decline
- **WHEN** the user answers no to the knock question
- **THEN** no request is sent

#### Scenario: Already knocked
- **WHEN** the user already knocked on the room and presses `RET` on it
- **THEN** `You already knocked on #club:s; waiting for a member to accept` is shown and nothing is asked

#### Scenario: Already knocked on a restricted knock room
- **WHEN** the user already knocked on a `knock_restricted` room and presses `RET` on it
- **THEN** the already-knocked message is shown and no join is offered or requested

### Requirement: Restricted knock rooms are joined first from the directory
For a `[knock]` room whose `join_rule` is `knock_restricted` and that the user has not already knocked on, `RET` SHALL offer the join (Join/Cancel) first, so a member of an allowed room joins directly; when that join fails with `M_FORBIDDEN`, the knock SHALL be offered as `neoment-join` offers it after a forbidden join.

#### Scenario: Allowed member
- **WHEN** the user presses `RET` on a `knock_restricted` room, picks Join and the join succeeds
- **THEN** the room opens and no knock is offered

#### Scenario: Not allowed
- **WHEN** that join fails with `M_FORBIDDEN` and the room summary has `join_rule` `knock_restricted`
- **THEN** `This room requires knocking. Knock? ` is asked

### Requirement: Join from the directory
`RET` on any other room SHALL ask `Do you want to join this room?` (Join/Cancel). On Join it SHALL send a join request for the room id and, on success, open the joined room next to the room list, as a space buffer when its `room_type` is `m.space` and as a room buffer otherwise, even before sync has the room's state. A failure SHALL show `Error joining room: <e>`.

#### Scenario: Join a room
- **WHEN** the user presses `RET` on a public room and picks Join
- **THEN** a join request for its room id is sent and its room buffer opens on success

#### Scenario: Join a space
- **WHEN** the user picks Join on a `[space]` line and the join succeeds before sync knows the room
- **THEN** the space buffer of that space opens

#### Scenario: Cancel
- **WHEN** the user picks Cancel
- **THEN** no request is sent

#### Scenario: Join fails
- **WHEN** the join request returns 403 with error `Forbidden`
- **THEN** `Error joining room: Forbidden` is shown

### Requirement: Room details
`i` SHALL show, in a separate read-only window that `q` closes, the details of the room at point: name, alias, room id, member count (unshortened), join rule, whether it is world readable, whether guests can join, its type (room or space) and the full topic. Missing values SHALL be shown as `None`; an absent join rule as `public`.

#### Scenario: Details
- **WHEN** point is on a space with alias `#s:s`, 1234 members, `join_rule` `knock`, `world_readable` true, `guest_can_join` false and topic `a\nb`
- **THEN** a window shows `Alias: #s:s`, `Members: 1234`, `Join rule: knock`, `World readable: yes`, `Guest access: no`, `Type: space` and both topic lines

#### Scenario: Close details
- **WHEN** the details window is selected and the user presses `q`
- **THEN** the details window is closed and the directory window is shown again

### Requirement: Directory keys
In the directory buffer, `RET`, `i`, `s`, `+` and `g` SHALL act as described above, `q` SHALL quit the window (leaving the buffer), `/` SHALL run `neoment-room-directory`, `f` and `F` SHALL open the room pickers, `l` SHALL toggle the room list and `?` SHALL describe the mode. Every action SHALL work from point with the keyboard.

#### Scenario: Quit window
- **WHEN** the user presses `q` in the directory
- **THEN** its window is quit and the buffer still exists

#### Scenario: Help
- **WHEN** the user presses `?` in the directory
- **THEN** the mode's key bindings are described

### Requirement: Directory entry points
`neoment-room-directory` SHALL be reachable from the `neoment-command` subcommand `room_directory`, from the key `/` in the room list, and from an entry labelled `Room directory` in the Rooms column of the Neoment menu.

#### Scenario: Subcommand
- **WHEN** the user picks `room_directory` in `neoment-command`
- **THEN** `neoment-room-directory` runs

#### Scenario: Menu
- **WHEN** the user opens the Neoment menu
- **THEN** the Rooms column has `Room directory`, which runs `neoment-room-directory`

### Requirement: Quit kills the directory buffers
`neoment-quit` SHALL kill the directory buffer and the room details buffer, and their requests in flight SHALL have no effect afterwards.

#### Scenario: Quit with the directory open
- **WHEN** the directory and the details buffer are open, a directory request is in flight, and the user runs `neoment-quit`
- **THEN** both buffers are killed and the request's response changes nothing
