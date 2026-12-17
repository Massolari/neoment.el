# Spec Delta

## MODIFIED Requirements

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

### Requirement: Empty directory results
When the first page of a search or of the popular rooms has no rooms, the buffer SHALL show the line `No rooms found`, except for the popular rooms of another server, which are handled as a hidden directory.

#### Scenario: Search without matches
- **WHEN** a search returns an empty `chunk`
- **THEN** the buffer shows `No rooms found` and no `Load more…` line

#### Scenario: Search on another server without matches
- **WHEN** a search in the directory of `other.org` returns an empty `chunk`
- **THEN** the buffer shows `No rooms found`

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

### Requirement: Directory keys
In the directory buffer, `RET`, `i`, `s`, `+`, `g` and `S` SHALL act as described above, `q` SHALL quit the window (leaving the buffer), `/` SHALL run `neoment-room-directory`, `f` and `F` SHALL open the room pickers, `l` SHALL toggle the room list and `?` SHALL describe the mode. Every action SHALL work from point with the keyboard.

#### Scenario: Quit window
- **WHEN** the user presses `q` in the directory
- **THEN** its window is quit and the buffer still exists

#### Scenario: Help
- **WHEN** the user presses `?` in the directory
- **THEN** the mode's key bindings are described

#### Scenario: Pick a server
- **WHEN** the user presses `S` in the directory
- **THEN** a server name is read in the minibuffer

### Requirement: Quit kills the directory buffers
`neoment-quit` SHALL kill every directory buffer, of any server, and the room details buffer, and their requests in flight SHALL have no effect afterwards.

#### Scenario: Quit with the directory open
- **WHEN** the directory and the details buffer are open, a directory request is in flight, and the user runs `neoment-quit`
- **THEN** both buffers are killed and the request's response changes nothing

#### Scenario: Quit with two servers open
- **WHEN** the directories of the user's server and of `other.org` are open and the user runs `neoment-quit`
- **THEN** both directory buffers are killed

## ADDED Requirements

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
