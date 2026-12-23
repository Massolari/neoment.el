# left-rooms Specification

## Purpose

Lets the user see the rooms they left, were kicked from or were banned from and have not forgotten, and, from the keyboard, forget them for good or join them again, without those rooms coming back to the main room list.

## Requirements

### Requirement: Left rooms command
`neoment-left-rooms` SHALL show `Not logged in` and do nothing when there is no active session. Otherwise it SHALL show the buffer `*neoment: left rooms*` in the window where rooms open (next to the room list, never replacing it) and select that window.

#### Scenario: Logged out
- **WHEN** the user runs `neoment-left-rooms` without a session
- **THEN** `Not logged in` is shown, no buffer is created and no request is sent

#### Scenario: From the room list
- **WHEN** the room list is selected and the user runs `neoment-left-rooms`
- **THEN** `*neoment: left rooms*` is shown and selected in another window and the room list window stays

### Requirement: Left rooms load on open
A new left rooms buffer SHALL immediately send the left rooms request, without prompting. When the buffer already exists, the command SHALL show it again with its content unchanged and SHALL NOT send a request. No request SHALL be sent at any other time than on open of a new buffer or on reload.

#### Scenario: First open
- **WHEN** the user runs `neoment-left-rooms` and the buffer does not exist
- **THEN** one left rooms request is sent

#### Scenario: Open again
- **WHEN** the buffer exists and the user runs `neoment-left-rooms` again
- **THEN** the same buffer is shown unchanged and no request is sent

### Requirement: Left rooms request
The left rooms request SHALL be `GET /_matrix/client/v3/sync` with the query `timeout=0`, `set_presence=offline` and an inline URL-encoded `filter`, and SHALL NOT have `since` or `full_state`. It SHALL be abandoned after 120 s on the client side, which counts as a failed request.

#### Scenario: Query
- **WHEN** the left rooms request is sent while the main sync already has a token
- **THEN** its query has `timeout=0`, `set_presence=offline` and `filter`, and has neither `since` nor `full_state`

#### Scenario: Presence untouched
- **WHEN** the user chose `unavailable` as their status and opens the left rooms list
- **THEN** the request has `set_presence=offline`, so it does not mark the user online

### Requirement: Left rooms filter
The filter SHALL set `room.include_leave` to `true`; filter out (`not_types` `["*"]`) presence, global account data, room account data and ephemeral events; keep a timeline of `limit` 1 with `types` `["m.room.member"]` and lazy-loaded members; and keep state of `types` `m.room.name`, `m.room.canonical_alias`, `m.room.create`, `m.room.join_rules` and `m.room.member`, with lazy-loaded members. The main sync filter SHALL stay as it is.

#### Scenario: Include leave
- **WHEN** the left rooms request is sent
- **THEN** its filter has `room.include_leave` `true` and a timeline `limit` of 1 with `types` `["m.room.member"]`

#### Scenario: Unneeded data left out
- **WHEN** the left rooms request is sent
- **THEN** its filter has `not_types` `["*"]` for `presence`, `account_data`, `room.account_data` and `room.ephemeral`

#### Scenario: Main sync unchanged
- **WHEN** the left rooms list was opened and the main sync sends its next request
- **THEN** the main sync filter does not have `include_leave`

### Requirement: Joined rooms excluded from the request
When the client holds at most 50 joined and invited rooms in all, the filter SHALL list their ids in `room.not_rooms`, so they are left out of the response. With more than 50, `room.not_rooms` SHALL NOT be sent, so the request URL stays short.

#### Scenario: Few rooms
- **WHEN** the client holds the joined rooms `!a:s` and `!b:s` and the invited room `!c:s`
- **THEN** the filter's `room.not_rooms` holds `!a:s`, `!b:s` and `!c:s`

#### Scenario: Many rooms
- **WHEN** the client holds 51 joined rooms
- **THEN** the filter has no `room.not_rooms`

### Requirement: Response leaves the client untouched
Only the response's `rooms.leave` SHALL be read. Its handling SHALL NOT add, change or remove any room, invite or knock of the client, SHALL NOT change the main sync token, SHALL NOT run the sync hooks, and SHALL NOT show removal notices. The main sync loop SHALL keep running while the request is in flight.

#### Scenario: Token and rooms kept
- **WHEN** the main sync token is `s1` and the left rooms response has `next_batch` `s9`, joined rooms and left rooms
- **THEN** the main sync token is still `s1`, and the client's rooms are the same as before the response

#### Scenario: Main sync keeps running
- **WHEN** the left rooms request is in flight
- **THEN** the main sync sends and handles its requests as before

### Requirement: Left room line
Each room of `rooms.leave` SHALL have one line with its name, its status and the date of the user's membership event, as `YYYY-MM-DD HH:MM` in the message time zone. The name SHALL be the non-empty `m.room.name`, else the canonical alias or its first alternative alias, else the room id. A room without a membership event SHALL have the status `left` and no date.

#### Scenario: Name falls back to the room id
- **WHEN** a left room `!x:s` has no name and no alias in its state
- **THEN** its line shows `!x:s`

#### Scenario: Name from the alias
- **WHEN** a left room has no `m.room.name` and the canonical alias `#dev:s`
- **THEN** its line shows `#dev:s`

### Requirement: Left room status
The status SHALL come from the user's last `m.room.member` event in the room's timeline, else in its state: `banned by <who>` for `ban`; for `leave` sent by the user, `invite rejected` after an invite, `knock withdrawn` after a knock, else `left`; for `leave` sent by another user, `invite withdrawn by <who>` after an invite, `knock declined by <who>` after a knock, `unbanned by <who>` after a ban, else `kicked by <who>`. A non-empty `reason` SHALL follow as `: <reason>`, first line only.

#### Scenario: Left
- **WHEN** the user's last membership event is a `leave` the user sent, with no previous invite or knock
- **THEN** the status is `left`

#### Scenario: Kicked with a reason
- **WHEN** `@mod:s`, named `Mod`, sent the user's `leave` with the reason `spam`
- **THEN** the status is `kicked by Mod: spam`

#### Scenario: Banned
- **WHEN** `@mod:s` sent the user's `ban` and has no display name in the response
- **THEN** the status is `banned by @mod:s`

#### Scenario: Unbanned
- **WHEN** `@mod:s`, named `Mod`, sent the user's `leave` and its previous membership was `ban`
- **THEN** the status is `unbanned by Mod`

#### Scenario: Rejected invite
- **WHEN** the user sent their own `leave` and its previous membership was `invite`
- **THEN** the status is `invite rejected`

### Requirement: Who removed the user
`<who>` SHALL be the non-empty string `displayname` of the sender's `m.room.member` event in the room's state or timeline of the response, else the sender's user id.

#### Scenario: Display name known
- **WHEN** the state of the left room has the member event of `@mod:s` with the display name `Mod`
- **THEN** `<who>` is `Mod`

### Requirement: Left rooms order
Rooms SHALL be listed from the most recent membership event to the oldest; rooms without a date SHALL come last, ordered by room id.

#### Scenario: Most recent first
- **WHEN** `!a:s` was left yesterday, `!b:s` today and `!c:s` has no membership event
- **THEN** the lines are, in order, `!b:s`, `!a:s`, `!c:s`

### Requirement: Left rooms header line
The header line SHALL show `Left rooms` followed by the number of rooms listed, as `Left rooms (3)`, and only `Left rooms` while nothing has loaded yet.

#### Scenario: Count
- **WHEN** three left rooms are listed
- **THEN** the header line is `Left rooms (3)`

### Requirement: Left rooms loading state
While the request is in flight, the buffer SHALL end with a `Loading…` line; rooms already listed SHALL stay and keep working.

#### Scenario: First load
- **WHEN** the buffer was just created and the response has not arrived
- **THEN** the buffer shows only `Loading…`

#### Scenario: Reload
- **WHEN** rooms are listed and the user presses `g`
- **THEN** the rooms stay, the last line is `Loading…`, and `f` and `j` still act on the room at point

### Requirement: Left rooms empty state
When a response has no left rooms, the buffer SHALL show `No left rooms`.

#### Scenario: Nothing left
- **WHEN** the response has no `rooms.leave`
- **THEN** the buffer shows `No left rooms` and the header line is `Left rooms (0)`

### Requirement: Left rooms error state
When the request fails, `Failed to load left rooms: <e>` SHALL be shown as an error, `<e>` being the readable error message, or `The server is rate limiting requests; try again later` for `M_LIMIT_EXCEEDED`. The buffer SHALL then show only `Could not load left rooms; press g to try again`.

#### Scenario: Server error
- **WHEN** the request returns 500 with the error `Internal error`
- **THEN** `Failed to load left rooms: Internal error` is shown and the buffer shows `Could not load left rooms; press g to try again`

#### Scenario: Timeout
- **WHEN** the request gets no answer within 120 s
- **THEN** the buffer shows `Could not load left rooms; press g to try again`

### Requirement: Stale left rooms responses
Each reload SHALL start a new load. A response SHALL be dropped, changing nothing and showing nothing, when it belongs to an older load, when its buffer was killed, or when the session that sent it is no longer the current one.

#### Scenario: Older load answers late
- **WHEN** the user presses `g` twice and the first response arrives after the second
- **THEN** the buffer shows the rooms of the second response

#### Scenario: Response for another session
- **WHEN** the response arrives after another session became the current one
- **THEN** the buffer is not changed and no message is shown

### Requirement: Left rooms buffer ends with the session
The left rooms buffer SHALL be killed when the session ends, on logout and when another account logs in, also while a request is in flight. `neoment-left-rooms` SHALL then create a new buffer and send a new request for the current session.

#### Scenario: Logout before the answer
- **WHEN** the user logs out while the request is in flight and its response arrives
- **THEN** the buffer was killed at logout, the response changes nothing and no message is shown

#### Scenario: Reopened after an account switch
- **WHEN** the list was loaded for `@me:s`, the user logs in as `@other:s` and runs `neoment-left-rooms`
- **THEN** a new buffer shows `Loading…`, a new request is sent, and only its response lists rooms

### Requirement: Left rooms reload
`g` SHALL send the left rooms request again and replace the listed rooms with its result. Point SHALL stay on the room it was on when that room is still listed, and go to the first line otherwise. Without an active session, `g` SHALL show `Not logged in` and send nothing.

#### Scenario: Room still listed
- **WHEN** point is on `!b:s` and the reload still lists `!b:s`
- **THEN** point is on the line of `!b:s`

### Requirement: Left rooms actions require the list's session
`f` and `j` SHALL act only for the session that loaded the list. Without an active session they SHALL show `Not logged in`; when another session is current they SHALL show `This list belongs to another session; press g to reload`. In both cases nothing SHALL be sent.

#### Scenario: Another session is current
- **WHEN** the list was loaded for `@me:s`, another session is current without the buffer having been killed, and the user presses `f` on a room
- **THEN** `This list belongs to another session; press g to reload` is shown and no request is sent

### Requirement: No room at point
`f` or `j` on a line without a room, such as `Loading…`, `No left rooms` or the error line, SHALL show `No room under the cursor` and send nothing.

#### Scenario: Empty list
- **WHEN** the buffer shows `No left rooms` and the user presses `f`
- **THEN** `No room under the cursor` is shown and no question is asked

### Requirement: Forget a left room
`f` SHALL ask `Forget the room <name> for good? ` (yes or no), `<name>` being the name of the room at point. Only on yes SHALL it send the forget request for that room. On success the line SHALL be removed and `Forgot room <name>` shown; on failure `Could not forget room <name>: <e>` SHALL be shown as an error and the line SHALL stay.

#### Scenario: Confirmed
- **WHEN** point is on `dev` (`!d:s`), the user presses `f` and answers yes, and the forget succeeds
- **THEN** `POST /_matrix/client/v3/rooms/%21d%3As/forget` was sent after the answer, the line of `dev` is gone and `Forgot room dev` is shown

#### Scenario: Declined
- **WHEN** the user presses `f` and answers no
- **THEN** no request is sent and the line stays

#### Scenario: Refused after a rejoin elsewhere
- **WHEN** the user joined `dev` again from another client and the forget fails with `User is in room`
- **THEN** `Could not forget room dev: User is in room` is shown and the line stays

#### Scenario: Line kept until the answer
- **WHEN** the user confirmed and the forget has not been answered yet
- **THEN** the line of the room is still listed

### Requirement: Point after removing a line
When a line is removed after a forget or a join, point SHALL stay on the same line number, or on the last line when the removed line was the last one, so the next room can be acted on at once.

#### Scenario: Middle line forgotten
- **WHEN** the rooms `a`, `b`, `c` are listed, point is on `b` and `b` is forgotten
- **THEN** point is on `c`

### Requirement: Join a left room again
`j` SHALL join the room at point without asking, through the server of its room id and of the sender of the user's membership event, besides the servers every join uses. On success the line SHALL be removed and the room SHALL open next to the room list, as a space when its create event says so. On failure `Error joining room: <e>` SHALL be shown with the server's error, and the line SHALL stay.

#### Scenario: Join succeeds
- **WHEN** point is on `dev` (`!d:s`) and the user presses `j` and the join succeeds
- **THEN** `POST /_matrix/client/v3/join/%21d%3As` was sent, the line of `dev` is gone and `dev` opens

#### Scenario: Banned
- **WHEN** the user presses `j` on a room they are banned from and the join fails with `You are banned from the room`
- **THEN** `Error joining room: You are banned from the room` is shown and the line stays

#### Scenario: Minibuffer busy
- **WHEN** the join succeeds while the minibuffer is active
- **THEN** the room is not opened over it and the line is still removed

### Requirement: Join a left room that requires knocking
When the room's join rule in the response is `knock`, `j` SHALL knock instead of joining, asking only `Reason (optional): `. When it is `knock_restricted`, `j` SHALL join first and offer to knock when the join is refused as forbidden. The line SHALL stay after a knock.

#### Scenario: Knock room
- **WHEN** the left room has the join rule `knock` and the user presses `j`
- **THEN** `Reason (optional): ` is asked and a knock is sent, not a join

### Requirement: Left rooms keys
In the left rooms buffer, `f`, `j` and `g` SHALL act as described above, `n` and `p` SHALL move point to the next and previous line, `q` SHALL quit the window (leaving the buffer) and `?` SHALL describe the mode. Every action SHALL work from point with the keyboard.

#### Scenario: Next room
- **WHEN** point is on the first room and the user presses `n`
- **THEN** point is on the second room

#### Scenario: Quit window
- **WHEN** the user presses `q`
- **THEN** the window is quit and the buffer still exists

### Requirement: Left rooms entry points
`neoment-left-rooms` SHALL be reachable with `M-x`, from the `neoment-command` subcommand `left_rooms`, and from an entry labelled `Left rooms` in the Rooms column of the Neoment menu.

#### Scenario: Subcommand
- **WHEN** the user picks `left_rooms` in `neoment-command`
- **THEN** `neoment-left-rooms` runs

#### Scenario: Menu
- **WHEN** the user opens the Neoment menu
- **THEN** the Rooms column has `Left rooms`, which runs `neoment-left-rooms`

### Requirement: Left rooms stay out of the room list
Rooms listed in the left rooms buffer SHALL NOT be added to the main room list or the room pickers.

#### Scenario: List opened
- **WHEN** the left rooms list shows `dev`
- **THEN** `dev` is not in the room list nor offered by the room pickers

### Requirement: Quit kills the left rooms buffer
`neoment-quit` SHALL kill the left rooms buffer, and a request in flight SHALL have no effect afterwards.

#### Scenario: Quit while loading
- **WHEN** the left rooms request is in flight and the user runs `neoment-quit`
- **THEN** the buffer is killed and the response changes nothing
