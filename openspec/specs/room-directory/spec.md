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

#### Scenario: Own server picked with S
- **WHEN** the user `@me:s` picks `s` with `S` and then runs `neoment-room-directory`
- **THEN** both show the same buffer `*neoment: room directory s*`

### Requirement: Directory loads on open
A new directory buffer SHALL immediately request the first page of the popular rooms (no search term), without prompting, and list the rooms in the order the server returns them. When the directory buffer already exists, the command SHALL show it again and SHALL NOT create another buffer or send a request.

#### Scenario: First open
- **WHEN** the user opens the directory for the first time
- **THEN** one public rooms request without a search term is sent and its rooms are listed in response order

#### Scenario: Open again
- **WHEN** the directory buffer exists and the user runs `neoment-room-directory` again
- **THEN** the same buffer is shown, with its content unchanged, and no request is sent

#### Scenario: Another server opened again
- **WHEN** the buffer of `other.org` exists and the user picks `other.org` with `S` again
- **THEN** that buffer is shown, with its content unchanged, and no request is sent

### Requirement: Public rooms request
Directory requests SHALL be `POST /_matrix/client/v3/publicRooms` with the body `limit` 30, `since` set to the page token only for a following page, and `filter` with `room_types` `[null, "m.space"]` and `generic_search_term` only when the search term is non-empty. The `server` query parameter SHALL be sent, set to the directory's server, for every request of another server's directory, and SHALL NOT be sent for the user's own directory.

#### Scenario: Popular rooms body
- **WHEN** the first page of the popular rooms is requested
- **THEN** the body is `{"limit":30,"filter":{"room_types":[null,"m.space"]}}`

#### Scenario: Search page body
- **WHEN** the second page of the search `emacs` is requested with the token `t1`
- **THEN** the body has `limit` 30, `since` `t1`, and a filter with `generic_search_term` `emacs` and `room_types` `[null,"m.space"]`

#### Scenario: Own server has no server parameter
- **WHEN** the user's own directory requests a page
- **THEN** the request has no `server` query parameter

#### Scenario: Another server's directory
- **WHEN** the directory of `other.org` requests its first page, a search or a following page
- **THEN** each request has the query parameter `server=other.org`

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
A room line SHALL show `[joined]` when the user is a member of the room, `[invited]` when the user has a pending invite to it, `[space]` when its `room_type` is `m.space`, `[knock]` when its `join_rule` is `knock` or `knock_restricted`, and `[preview]` when it is not a space, the user is not a member, and its `world_readable` is `true`. A line may show several markers, in that order.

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
- **WHEN** a listed room is public, not a space, not world readable, and the user is neither a member nor invited
- **THEN** its line shows no marker

#### Scenario: World readable room
- **WHEN** a listed room has `world_readable` `true`, is not a space, and the user is not a member
- **THEN** its line shows `[preview]`

#### Scenario: Joined world readable room
- **WHEN** the user is a member of a listed room with `world_readable` `true`
- **THEN** its line shows `[joined]` and not `[preview]`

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
When the first page of a search or of the popular rooms has no rooms, the buffer SHALL show the line `No rooms found`, except for the popular rooms of another server, which are handled as a hidden directory.

#### Scenario: Search without matches
- **WHEN** a search returns an empty `chunk`
- **THEN** the buffer shows `No rooms found` and no `Load more…` line

#### Scenario: Search on another server without matches
- **WHEN** a search in the directory of `other.org` returns an empty `chunk`
- **THEN** the buffer shows `No rooms found`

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

#### Scenario: Unreachable server
- **WHEN** the first page of the directory of `other.org` fails with a connection error or a timeout
- **THEN** the buffer shows `Could not load rooms; press g to try again`, and `g` sends the request again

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
`RET` on a `[knock]` room the user is neither a member of nor invited to SHALL show `You already knocked on <x>; waiting for a member to accept` when the user already knocked on it. Otherwise, for `join_rule` `knock`, it SHALL ask `This room requires knocking. Knock? ` and, on yes, `Reason (optional): `, then knock as `neoment-knock` does. `<x>` is the room's alias, else its id. In another server's directory the knock SHALL go through that server too.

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

#### Scenario: Knock from another server's directory
- **WHEN** the user knocks on a `knock` room from the directory of `other.org`
- **THEN** the knock request's `via` contains `other.org`

### Requirement: Restricted knock rooms are joined first from the directory
For a `[knock]` room whose `join_rule` is `knock_restricted` and that the user has not already knocked on, `RET` SHALL offer the join (Join/Cancel) first, so a member of an allowed room joins directly; when that join fails with `M_FORBIDDEN`, the knock SHALL be offered as `neoment-join` offers it after a forbidden join. In another server's directory the join, the room summary request and the knock SHALL go through that server too.

#### Scenario: Allowed member
- **WHEN** the user presses `RET` on a `knock_restricted` room, picks Join and the join succeeds
- **THEN** the room opens and no knock is offered

#### Scenario: Not allowed
- **WHEN** that join fails with `M_FORBIDDEN` and the room summary has `join_rule` `knock_restricted`
- **THEN** `This room requires knocking. Knock? ` is asked

#### Scenario: Restricted knock room of another server
- **WHEN** the user picks Join on a `knock_restricted` room in the directory of `other.org`
- **THEN** the join request's `via` contains `other.org`

### Requirement: Join from the directory
`RET` on any other room SHALL ask `Do you want to join this room?` (Join/Cancel). On Join it SHALL send a join request for the room id and, on success, open the joined room next to the room list, as a space buffer when its `room_type` is `m.space` and as a room buffer otherwise, even before sync has the room's state. A failure SHALL show `Error joining room: <e>`. In another server's directory the join's `via` SHALL contain that server.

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

#### Scenario: Join from another server's directory
- **WHEN** the user `@me:s` picks Join on a room in the directory of `other.org`
- **THEN** the join request's `via` is `s`, `matrix.org` and `other.org`

#### Scenario: Join from the own directory
- **WHEN** the user `@me:s` picks Join on a room in their own directory
- **THEN** the join request's `via` is `s` and `matrix.org`

### Requirement: Room details
`i` SHALL show, in a separate read-only window that `q` closes, the details of the room at point: name, alias, room id, member count (unshortened), join rule, whether it is world readable, whether guests can join, its type (room or space) and the full topic. Missing values SHALL be shown as `None`; an absent join rule as `public`.

#### Scenario: Details
- **WHEN** point is on a space with alias `#s:s`, 1234 members, `join_rule` `knock`, `world_readable` true, `guest_can_join` false and topic `a\nb`
- **THEN** a window shows `Alias: #s:s`, `Members: 1234`, `Join rule: knock`, `World readable: yes`, `Guest access: no`, `Type: space` and both topic lines

#### Scenario: Close details
- **WHEN** the details window is selected and the user presses `q`
- **THEN** the details window is closed and the directory window is shown again

### Requirement: Directory keys
In the directory buffer, `RET`, `i`, `p`, `s`, `+`, `g` and `S` SHALL act as described above, `q` SHALL quit the window (leaving the buffer), `/` SHALL run `neoment-room-directory`, `f` and `F` SHALL open the room pickers, `l` SHALL toggle the room list and `?` SHALL describe the mode. Every action SHALL work from point with the keyboard.

#### Scenario: Quit window
- **WHEN** the user presses `q` in the directory
- **THEN** its window is quit and the buffer still exists

#### Scenario: Help
- **WHEN** the user presses `?` in the directory
- **THEN** the mode's key bindings are described

#### Scenario: Pick a server
- **WHEN** the user presses `S` in the directory
- **THEN** a server name is read in the minibuffer

#### Scenario: Preview key
- **WHEN** the user presses `p` on a room line in the directory
- **THEN** that room is previewed

### Requirement: Directory entry points
`neoment-room-directory` SHALL be reachable from the `neoment-command` subcommand `room_directory`, from the key `/` in the room list, and from an entry labelled `Room directory` in the Rooms column of the Neoment menu.

#### Scenario: Subcommand
- **WHEN** the user picks `room_directory` in `neoment-command`
- **THEN** `neoment-room-directory` runs

#### Scenario: Menu
- **WHEN** the user opens the Neoment menu
- **THEN** the Rooms column has `Room directory`, which runs `neoment-room-directory`

### Requirement: Quit kills the directory buffers
`neoment-quit` SHALL kill every directory buffer, of any server, and the room details buffer, and their requests in flight SHALL have no effect afterwards.

#### Scenario: Quit with the directory open
- **WHEN** the directory and the details buffer are open, a directory request is in flight, and the user runs `neoment-quit`
- **THEN** both buffers are killed and the request's response changes nothing

#### Scenario: Quit with two servers open
- **WHEN** the directories of the user's server and of `other.org` are open and the user runs `neoment-quit`
- **THEN** both directory buffers are killed

### Requirement: Pick a directory server
`S` SHALL read a server name with completion. The candidates SHALL be, in this order and without duplicates: the user's server, the servers of `neoment-room-directory-servers`, then the servers added during this Emacs session. A name that is not a candidate SHALL be accepted too. The default, shown in the prompt and picked by an empty answer, SHALL be the first candidate that is not the server of the current directory buffer.

#### Scenario: Candidate order
- **WHEN** the user `@me:s` has `neoment-room-directory-servers` `("matrix.org" "gitter.im")`, added `x.org` earlier in the session and presses `S`
- **THEN** the candidates are `s`, `matrix.org`, `gitter.im` and `x.org`, in that order

#### Scenario: Duplicates removed
- **WHEN** the user `@me:matrix.org` has the default `neoment-room-directory-servers` and presses `S`
- **THEN** `matrix.org` is offered once

#### Scenario: Typed server
- **WHEN** the user presses `S` and types `other.org`, which is not a candidate
- **THEN** the directory of `other.org` is shown

#### Scenario: Default from the own directory
- **WHEN** the user `@me:s` with the default `neoment-room-directory-servers` presses `S` in the own directory and answers with an empty RET
- **THEN** the prompt is `Room directory server (default matrix.org): ` and the directory of `matrix.org` is shown

#### Scenario: Default from another directory
- **WHEN** the user `@me:s` presses `S` in the directory of `matrix.org`
- **THEN** the default is `s`

### Requirement: Default directory servers
The user option `neoment-room-directory-servers` SHALL be a list of server names whose default is `("matrix.org")`.

#### Scenario: Default
- **WHEN** the user has not customized `neoment-room-directory-servers`
- **THEN** its value is `("matrix.org")`

### Requirement: Directory server name validation
The server name read by `S` SHALL be trimmed of surrounding whitespace. An empty name, a name with a scheme (such as `https://`), a name with a path, a name with whitespace inside, or a name starting with `#` or `@` (a room alias or user id) SHALL be rejected with a message saying so, and no buffer is shown and no request is sent. A `host` or `host:port` name SHALL be accepted.

#### Scenario: Surrounding whitespace
- **WHEN** the user enters `  other.org  `
- **THEN** the directory of `other.org` is shown

#### Scenario: Host and port
- **WHEN** the user enters `other.org:8448`
- **THEN** the directory of `other.org:8448` is shown

#### Scenario: Empty name
- **WHEN** the user enters a blank name
- **THEN** a message asks for a server name and nothing else happens

#### Scenario: Scheme
- **WHEN** the user enters `https://other.org`
- **THEN** a message says to enter the server name without a scheme and nothing else happens

#### Scenario: Path
- **WHEN** the user enters `other.org/rooms`
- **THEN** a message says to enter the server name without a path and nothing else happens

#### Scenario: Whitespace inside
- **WHEN** the user enters `other org`
- **THEN** a message says to enter the server name without spaces and nothing else happens

#### Scenario: Room alias or user id
- **WHEN** the user enters `#emacs:matrix.org` or `@me:matrix.org`
- **THEN** a message says to enter a server name, not a room alias or a user id, and nothing else happens

### Requirement: Session directory servers
A valid server name picked with `S` that is not already a candidate SHALL be added at the end of the session list, so it is a candidate of later `S` prompts until Emacs exits. It SHALL NOT be saved anywhere by this alone.

#### Scenario: Added once
- **WHEN** the user picks the new server `x.org` twice with `S`
- **THEN** `x.org` is in the session list once and is offered by the next `S`

#### Scenario: Configured server not added
- **WHEN** the user picks `matrix.org`, which is in `neoment-room-directory-servers`
- **THEN** the session list does not change

### Requirement: Offer to save a directory server
After the first successful load of the popular rooms or of a search from a server of the session list that is not in `neoment-room-directory-servers`, neoment SHALL ask once `Save <server> to neoment-room-directory-servers?`. On yes it SHALL add the server at the end of the option and save it with `customize-save-variable`. The question SHALL be asked at most once per server per Emacs session, whatever the answer.

#### Scenario: Save accepted
- **WHEN** the first page of `x.org`, a session server, loads successfully and the user answers yes
- **THEN** `x.org` is added to `neoment-room-directory-servers` and the option is saved


#### Scenario: Asked once
- **WHEN** the user answered no for `x.org` and then reloads, searches, or opens `x.org` again
- **THEN** the question is not asked again

#### Scenario: Not after a failure
- **WHEN** the first page of `x.org` fails or `x.org` hides its directory
- **THEN** no question is asked, and it is asked after a later successful load

#### Scenario: Not for configured servers
- **WHEN** the directory of `matrix.org`, which is in `neoment-room-directory-servers`, loads
- **THEN** no question is asked

### Requirement: Failure to save a directory server
When saving `neoment-room-directory-servers` after a yes fails, neoment SHALL show the error notification `Could not save <server>: <error>`.

#### Scenario: Save fails
- **WHEN** the user answers yes for `x.org` and saving the option fails with `Cannot write custom file`
- **THEN** the error notification `Could not save x.org: Cannot write custom file` is shown

### Requirement: One directory buffer per server
Each server SHALL have its own directory buffer, named `*neoment: room directory <server>*`, with its own search term, page token, rooms and loads. Showing the directory of another server SHALL leave the previous buffer as it was, and a response SHALL only change the buffer of the server it was requested for.

#### Scenario: New server buffer
- **WHEN** the user presses `S` in the own directory and picks `other.org`
- **THEN** the buffer `*neoment: room directory other.org*` is shown in the same window, its first page is requested, and the own directory buffer still exists unchanged

#### Scenario: Separate state
- **WHEN** the user searches `emacs` in the directory of `a.org` and then opens the directory of `b.org`
- **THEN** the header line of `b.org` shows `popular rooms`, and the header line of `a.org` still shows `"emacs"` with its rooms

#### Scenario: Response for the other buffer
- **WHEN** a request of `a.org` is in flight and the user opens and searches the directory of `b.org`
- **THEN** the response of `a.org` changes only the buffer of `a.org`

### Requirement: Hidden directory of another server
For another server's directory, a first page of the popular rooms that fails with error code `M_FORBIDDEN` or HTTP status 401, 403 or 404, or that has no rooms, SHALL show the line `<server> does not share its room directory with other servers` in place of the rooms and the same text as an error notification, instead of the directory error messages. `g` SHALL try again.

#### Scenario: Forbidden
- **WHEN** the first page of `other.org` fails with `errcode` `M_FORBIDDEN`
- **THEN** the buffer shows `other.org does not share its room directory with other servers` and the same notification is shown

#### Scenario: Not found
- **WHEN** the first page of `other.org` fails with status 403 or 404
- **THEN** the buffer shows `other.org does not share its room directory with other servers`

#### Scenario: Empty popular rooms
- **WHEN** the popular rooms of `other.org` come back with an empty `chunk`
- **THEN** the buffer shows `other.org does not share its room directory with other servers` instead of `No rooms found`

#### Scenario: Own server forbidden
- **WHEN** the first page of the user's own directory fails with `M_FORBIDDEN` and error `Forbidden`
- **THEN** `Failed to load the room directory: Forbidden` is shown, as for any other error

### Requirement: Errors of another server's directory that are not hidden
For another server's directory, a 401 with error code `M_UNKNOWN_TOKEN` or `M_MISSING_TOKEN` (the user's session, not the directory) and any error of a search SHALL be shown as other directory errors, not as a hidden directory.

#### Scenario: Expired session
- **WHEN** the first page of `other.org` fails with status 401, `errcode` `M_UNKNOWN_TOKEN` and error `Token expired`
- **THEN** `Failed to load the room directory: Token expired` is shown, as for any other error

#### Scenario: Search error
- **WHEN** a search in the directory of `other.org` fails with `M_FORBIDDEN` and error `Forbidden`
- **THEN** `Failed to load the room directory: Forbidden` is shown, as for any other error

### Requirement: Preview from the directory
`p` on a room line SHALL preview that room without joining (see room-preview), passing the directory's `via` servers (the directory's server for another server's directory) and the entry's `join_rule` and canonical alias for a later join or knock. On a line without a room `p` SHALL show `No room under the cursor` and send no request.

#### Scenario: Preview from another server's directory
- **WHEN** the user presses `p` on a world-readable room in the directory of `other.org`
- **THEN** the room summary request has `other.org` among its `via` servers and the preview of the room opens

#### Scenario: Join from a directory preview
- **WHEN** the user then presses `j` in that preview and picks Join
- **THEN** the join request's `via` contains `other.org`

#### Scenario: No room at point
- **WHEN** point is on the `Loading…` line and the user presses `p`
- **THEN** `No room under the cursor` is shown and no request is sent

### Requirement: Directory preview of joined rooms, spaces and unreadable rooms
`p` on a room the user is a member of SHALL open it, and on a `[space]` line SHALL open that space's buffer without joining. When the entry has `world_readable` `false`, `p` SHALL offer to join or knock as the preview does for a room that cannot be previewed, without requesting messages.

#### Scenario: Preview a joined room
- **WHEN** the user is a member of the room on the line and presses `p`
- **THEN** the room buffer opens and no preview request is sent

#### Scenario: Preview a space
- **WHEN** the user presses `p` on a `[space]` line they have not joined
- **THEN** the space buffer of that space opens and no join request is sent

#### Scenario: Not world readable
- **WHEN** the entry has `world_readable` `false` and `join_rule` `public`, and the user presses `p`
- **THEN** no `/messages` request is sent and `This room can't be previewed; join it to read messages` is asked with Join and Cancel
