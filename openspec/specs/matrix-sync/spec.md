# matrix-sync Specification

## Purpose

Keeps the local model in step with the homeserver. It runs a continuous `/sync` long-poll loop, reports sync status, retries on errors, and applies invited, joined and left rooms, global account data and presence in a fixed order.

## Requirements

### Requirement: Sync request
Each sync SHALL `GET /_matrix/client/v3/sync` with:
- the inline URL-encoded filter `{"room":{"state":{"lazy_load_members":true},"timeline":{"limit":1,"lazy_load_members":true}}}`
- `full_state=true` only on the first sync
- `set_presence=<desired presence or "online">`
- `since=<sync_token>` when one exists
- `timeout=30000`

The request SHALL have a client-side timeout of 45 s. Reaching it counts as a sync error.

#### Scenario: First sync
- **WHEN** no sync has completed yet
- **THEN** the request includes `full_state=true` and no `since`

#### Scenario: Desired presence
- **WHEN** the user chose `unavailable` as their status
- **THEN** the next sync request uses `set_presence=unavailable`

#### Scenario: Silent connection drop
- **WHEN** the connection dies without an error after the laptop wakes from sleep
- **THEN** after 45 s the request fails as a sync error and the loop retries

### Requirement: Continuous sync loop
Until stopped, the next sync SHALL start at once on success, after the wait described in "Wait for the encryption helper" when it applies, or after the backoff delay on a handled error. Two syncs MUST never run at the same time. `neoment-sync-start` SHALL show `Synchronization started` and `neoment-sync-stop` SHALL show `Synchronization stopped`.

#### Scenario: Start while running
- **WHEN** `neoment-sync-start` is called while a sync request is in flight
- **THEN** no second concurrent sync request is issued

#### Scenario: Start while waiting
- **WHEN** `neoment-sync-start` is called while the next sync request waits for the encryption helper
- **THEN** one sync request is sent after the wait

### Requirement: Sync response processing errors
An error while processing a sync response that is not contained to one event or one room SHALL be reported as a sync error, the sync token SHALL still advance to the response's `next_batch` when it is a string, and the loop SHALL continue.

#### Scenario: Processing error
- **WHEN** an error that is not contained to one event or one room is raised while a sync response with `next_batch` `s2` is processed
- **THEN** the error is reported as a sync error, the sync token is `s2`, and the next sync still starts

### Requirement: Non-local exit while processing a sync response
When processing a sync response is left by a non-local exit instead of an error, such as quitting the debugger that `debug-on-error` opened, the sync token SHALL NOT change and, while the loop is still running, the next sync SHALL be scheduled after 1 s, so the loop SHALL continue.

#### Scenario: Debugger quit during processing
- **WHEN** `debug-on-error` is `t`, an event of a sync response raises an error, and the user quits the debugger
- **THEN** the sync token is unchanged and a retry is scheduled after 1 s

#### Scenario: Non-local exit after the loop was stopped
- **WHEN** processing a sync response is left by a non-local exit after `neoment-sync-stop` was called
- **THEN** no further sync is scheduled

### Requirement: Sync status
The client SHALL expose a sync status with `kind` (`syncing`/`stopped`), `last_sync` (epoch seconds) and `current_count`, for the room list to show.

#### Scenario: After a successful sync
- **WHEN** a sync completes
- **THEN** `last_sync` is updated to the current time

### Requirement: Sync error retries
For up to 3 consecutive errors, the client SHALL show `Error syncing: <error>\nRetrying...`. After that it SHALL show only `Error syncing: <error>`. Each error SHALL be retried after the backoff delay. An expired session SHALL stop the loop.

#### Scenario: Fourth consecutive error
- **WHEN** the fourth consecutive sync error occurs
- **THEN** the message is `Error syncing: <error>` without `Retrying...`

### Requirement: Sync error backoff
After the n-th consecutive sync error, the client SHALL retry after 2^(n-1) s, capped at 60 s: 1 s, 2 s, 4 s, 8 s, 16 s, 32 s, then 60 s. Any sync error, including a failure to process a response, SHALL count toward the backoff. A successful sync, `neoment-sync-start` and `neoment-sync-stop` SHALL reset the count, so the next error waits 1 s. The retry after a non-local exit out of processing SHALL wait 1 s and SHALL NOT count as an error or reset the count.

#### Scenario: Delay doubles with each consecutive error
- **WHEN** four consecutive sync requests fail
- **THEN** the retries are scheduled after 1 s, 2 s, 4 s and 8 s

#### Scenario: Delay is capped
- **WHEN** the ninth consecutive sync error occurs
- **THEN** the retry is scheduled after 60 s

#### Scenario: Processing failure counts toward the backoff
- **WHEN** a sync request fails, and processing the response of the next one raises an error that is not contained to one event or one room
- **THEN** that processing failure is the second consecutive error and is retried after 2 s

#### Scenario: Success resets the backoff
- **WHEN** three sync requests fail, the next one succeeds, and the one after fails
- **THEN** the retry after that last error is scheduled after 1 s, and its message ends with `Retrying...`

#### Scenario: Start resets the backoff
- **WHEN** five consecutive sync requests have failed and `neoment-sync-start` is called, and the sync it sends fails
- **THEN** the retry is scheduled after 1 s

#### Scenario: Non-local exit after errors
- **WHEN** two consecutive sync requests have failed and processing the next response is left by a non-local exit while the loop is running
- **THEN** the retry is scheduled after 1 s and the next sync error is still the third consecutive one, retried after 4 s

### Requirement: Processing order
A sync response SHALL be processed in this order: clear notification candidates, give the crypto sections to the encryption helper when one is used, `rooms.knock`, `rooms.invite`, `rooms.join`, `rooms.leave`, global `account_data`, `presence`, clear notification candidates again. Afterwards the room list (if open) SHALL refresh, and so SHALL every open room buffer whose room changed. Processing the rooms SHALL NOT wait for the helper's answer.

#### Scenario: Open room changed
- **WHEN** a sync brings a new message for a room whose buffer is open
- **THEN** that room buffer is re-rendered and buffers of unchanged rooms are not

#### Scenario: Knock processed before the other sections
- **WHEN** a sync response has rooms in `rooms.knock` and `rooms.join`
- **THEN** the knocked rooms are recorded before the joined rooms are processed

#### Scenario: Crypto sections first
- **WHEN** a sync response has `to_device` events and rooms, and a helper is ready
- **THEN** the helper is sent the events before any room is processed, and the rooms are shown without waiting for its answer

### Requirement: Invited rooms
For each room in `rooms.invite`, the client SHALL read stripped `invite_state.events`:
- `m.room.name` → name, when not empty
- `m.room.canonical_alias` → alias = the alias, or the first `alt_aliases` entry
- `m.room.topic` → topic
- `m.room.avatar` → avatar_url
- `m.room.member` with `join` → member, using displayname when it is a string, otherwise the member's id; a member event whose `state_key` is not a string is ignored

#### Scenario: Invite named by alias
- **WHEN** an invite has only a canonical alias `#dev:example.org`
- **THEN** the invited room's display name is `#dev:example.org`

#### Scenario: Invited member with a non-string display name
- **WHEN** an invite `!i:s` has no name or alias, and its stripped state has a `join` for `@bob:s` with `displayname` `5` and a `join` for `@carol:s` with displayname `Carol`
- **THEN** the invited room's display name is `@bob:s, Carol`, and no error is signaled when the room list or room info renders the invite

#### Scenario: Invited member with a non-string state key
- **WHEN** an invite's stripped state has a `join` member event whose `state_key` is `5`
- **THEN** the invited room gains no member from it, and saving the session signals no error

### Requirement: Joined rooms
For each room in `rooms.join`, the client SHALL process, in this order: `account_data.events`, `state.events`, `timeline.events`, `summary`, `ephemeral.events`, `unread_notifications`. It SHALL set `joined_member_count` from `summary["m.joined_member_count"]`. When the unread counts change, it SHALL update them and fire the notification trigger with the old and new counts.

#### Scenario: Unread counts change
- **WHEN** `notification_count` goes from 0 to 2
- **THEN** the room's count becomes 2 and the desktop-notification trigger gets old=0, new=2

### Requirement: Room name from heroes
When a room has no explicit name and no alias, the client SHALL name it from `summary` heroes:
- if `#heroes >= joined + invited - 1`, the hero names joined by `", "`
- otherwise, if `joined + invited > 1`, `"<h1>, <h2> and <n> others"`
- otherwise `"Empty room"`, or `"Empty room (was <h1> and <n> others)"`, or `"Empty room (was <h1>)"`

#### Scenario: Two heroes, five members
- **WHEN** an unnamed room without aliases has heroes Alice and Bob, with 5 joined and 0 invited
- **THEN** the name is `Alice, Bob and 3 others`

#### Scenario: Alias wins over heroes
- **WHEN** an unnamed room has alias `#dev:s` and heroes Alice and Bob
- **THEN** the name is `#dev:s`

### Requirement: Left rooms
`rooms.leave` SHALL apply only to known (joined or invited) rooms and remove them from the list. Unknown rooms MUST NOT be created. When a known room is removed, every live room and thread buffer of that room SHALL be killed, in the initial sync too; buffers of other rooms SHALL stay live. Outside the initial sync, if another user sent the user's last `leave`/`ban` event, the client SHALL show the dialog `Room: <name>\n\n<membership text>\n\nPress OK to acknowledge.` (see Removal notice).

#### Scenario: Kicked by another user
- **WHEN** a non-initial sync reports the user left because `@mod` sent a `leave`
- **THEN** the room is removed and the dialog shows `Membership: <user> was removed from the room by <mod>`

#### Scenario: Self-leave
- **WHEN** the user's own leave arrives in `rooms.leave`
- **THEN** the room is removed and no dialog is shown

#### Scenario: Unknown room
- **WHEN** `rooms.leave` contains a room the client never knew
- **THEN** no room is created

#### Scenario: Removed room closes its buffers
- **WHEN** a sync reports a known room in `rooms.leave` while its room buffer and one of its thread buffers are open
- **THEN** both buffers are killed

#### Scenario: Kicked or banned room closes its buffers before the dialog
- **WHEN** a non-initial sync reports the user was kicked or banned by another user while the room buffer is open
- **THEN** the room buffer is killed and the acknowledgement dialog is still shown

#### Scenario: Self-leave from another client closes its buffers
- **WHEN** the user's own leave, sent from another client, arrives in `rooms.leave` while the room buffer is open
- **THEN** the room buffer is killed and no dialog is shown

#### Scenario: Initial sync closes the buffers of a left room
- **WHEN** the initial sync reports a known room in `rooms.leave` while its room buffer is open
- **THEN** the room buffer is killed and no dialog is shown

#### Scenario: Other rooms keep their buffers
- **WHEN** a sync removes one room while a buffer of a different room is open
- **THEN** the other room's buffer stays live

#### Scenario: A failing removal hook does not stop the removal
- **WHEN** a function on `neoment-client-room-removed-functions` signals an error while sync removes a room the user was kicked from
- **THEN** the room is still removed, its buffers are still killed, the acknowledgement dialog is still shown and the error is reported with a message

### Requirement: Removal notice
The dialog shown when another user removes the user from a room SHALL be asked in the minibuffer, in GUI and terminal frames alike, also when the minibuffer is already in use. Its prompt SHALL list the keys: `o` OK and, when `neoment-forget-on-leave` is `ask`, `f` Forget room. `o`, `RET` and `C-g` SHALL close the notice and send nothing, on every supported Emacs version.

#### Scenario: Acknowledged
- **WHEN** the user presses `o` or `RET` in the notice, or quits it with `C-g`
- **THEN** the notice closes and no request is sent

#### Scenario: Forget turned off
- **WHEN** `neoment-forget-on-leave` is `nil` and another user kicks the user
- **THEN** the notice offers OK only

#### Scenario: Several rooms at once
- **WHEN** one sync reports that the user was kicked from two rooms
- **THEN** both notices are shown one after the other, each naming its room

#### Scenario: Minibuffer in use
- **WHEN** the notice opens while the user is typing a command name after `M-x`, and the user closes it
- **THEN** the `M-x` prompt is back with the text typed so far

### Requirement: Forget from the notice
`f` in the notice SHALL ask `Forget the room <name> for good? ` and send the forget request (see room-membership) only once the user typed `yes` in full, whatever `use-short-answers` says. The client SHALL then show `Forgot room <name>` or the error `Could not forget room <name>: <e>`.

#### Scenario: Forget confirmed
- **WHEN** the user was kicked from `!r:s` named `dev`, presses `f` in the notice and types `yes`
- **THEN** `POST /_matrix/client/v3/rooms/%21r%3As/forget` is sent and `Forgot room dev` is shown

#### Scenario: Forget declined
- **WHEN** the user presses `f` in the notice and answers no, or quits the question with `C-g`
- **THEN** no request is sent

#### Scenario: Notice opens while typing
- **WHEN** the notice opens while the user is typing `for you`, so that `f` picks Forget room
- **THEN** the rest of the text does not confirm the question and no request is sent

#### Scenario: Forget fails
- **WHEN** the user forgets the room `dev` from the notice and the server refuses, for example because the user joined it again from another client
- **THEN** the error `Could not forget room dev: <e>` is shown

#### Scenario: Session ended while the notice is open
- **WHEN** the user logs out while the notice is open and then chooses to forget the room
- **THEN** no request is sent

### Requirement: Automatic forget after a removal
When `neoment-forget-on-leave` is `t` and a removal calls for that dialog (see Left rooms), the client SHALL send the forget request without asking, then show the dialog, offering OK only, with a line `Forgot room <name>` or `Could not forget room <name>: <e>` before `Press OK to acknowledge.` The user's own leaves arriving in `rooms.leave`, rooms left in the initial sync, unknown rooms and declined knocks SHALL NOT be forgotten.

#### Scenario: Banned with automatic forget
- **WHEN** the option is `t` and `@mod` bans the user from the known room `dev`
- **THEN** the forget request is sent and the dialog shows `Room: dev\n\n<membership text>\n\nForgot room dev\n\nPress OK to acknowledge.`

#### Scenario: Automatic forget fails
- **WHEN** the option is `t`, the user is kicked from `dev` and the forget fails with `Too Many Requests`
- **THEN** the dialog is still shown, with the line `Could not forget room dev: Too Many Requests`

#### Scenario: Left from another client
- **WHEN** the option is `t` and the user's own leave, sent from another client, arrives in `rooms.leave`
- **THEN** no forget request is sent and no dialog is shown

#### Scenario: Declined knock
- **WHEN** the option is `t` and a member declines the user's knock
- **THEN** no forget request is sent

### Requirement: Global account data
`m.direct` SHALL set `is_direct = true` on every listed room that already exists. `m.push_rules` SHALL replace the stored push ruleset. `m.ignored_user_list` SHALL replace the stored ignored users (see `ignored-users`); an initial sync without it SHALL leave nobody ignored. `im.ponies.user_emotes` and `im.ponies.emote_rooms` SHALL replace the stored user image pack data (see `image-packs`); an initial sync without them SHALL leave them known and empty.

#### Scenario: m.direct
- **WHEN** `m.direct` lists room `!a:s` for `@bob:s`
- **THEN** room `!a:s` is direct

#### Scenario: m.ignored_user_list
- **WHEN** the top-level account data of a sync holds `m.ignored_user_list` with `{"ignored_users": {"@b:s": {}}}`
- **THEN** `@b:s` is ignored

#### Scenario: Initial sync without an ignored list
- **WHEN** an initial sync (no `since` token) has no `m.ignored_user_list` in its account data
- **THEN** the ignored list is known and empty

#### Scenario: Image pack account data
- **WHEN** the top-level account data of a sync holds `im.ponies.user_emotes`
- **THEN** the stored user pack holds its content

### Requirement: Presence
`m.presence` events SHALL record `presence`, `last_active_ago`, `status_msg` and `currently_active` for each user.

#### Scenario: Presence update
- **WHEN** a presence event says `@bob:s` is `unavailable`
- **THEN** the stored presence for `@bob:s` is `unavailable`

### Requirement: Timeline state wins over the state block
A joined room's `state.events` describes the room before its `timeline.events`. When both carry the same state (same type and state key), the value from `timeline.events` SHALL be the room's current state. State only present in `state.events` SHALL still apply. Events in `state.events` MUST NOT add timeline state messages; only `timeline.events` does.

#### Scenario: Room renamed inside a limited timeline
- **WHEN** a limited sync for a joined room has `m.room.name` `Old` (ts 100) in `state.events` and `m.room.name` `New` (ts 2000) in `timeline.events`
- **THEN** the room's name is `New`

#### Scenario: Member who joined in the timeline stays a member
- **WHEN** a limited sync has `@bob:s` with membership `leave` in `state.events` and `@bob:s` with membership `join` in `timeline.events`
- **THEN** `@bob:s` is a member of the room

#### Scenario: State block alone still applies
- **WHEN** a sync has `m.room.topic` `Hello` in `state.events` and no topic event in `timeline.events`
- **THEN** the room's topic is `Hello`

#### Scenario: Only the timeline adds state messages
- **WHEN** a limited sync for a tracked room has `m.room.name` `Old` (ts 100) in `state.events` and `m.room.name` `New` (ts 2000) from Alice in `timeline.events`
- **THEN** the timeline has `Alice set the room name to New` and no message for `Old`

### Requirement: Invited room display name
An invited room's display name SHALL be its name, otherwise its alias, otherwise its other members' names, otherwise `Empty room`. The result MUST NOT depend on the order in which the stripped state events arrive.

#### Scenario: Invite name wins over a later alias
- **WHEN** an invite's stripped state has `m.room.name` `Dev` followed by `m.room.canonical_alias` `#dev:s`
- **THEN** the invited room's display name is `Dev`

#### Scenario: Invite alias then name
- **WHEN** an invite's stripped state has `m.room.canonical_alias` `#dev:s` followed by `m.room.name` `Dev`
- **THEN** the invited room's display name is `Dev`

### Requirement: Failing events are skipped during sync
When one event of a sync response raises an error while it is applied, the client SHALL skip that event and still apply the other events of the response, in every event list (room account data, state, timeline, ephemeral, invite state, global account data, presence). The sync SHALL count as successful and its token SHALL advance.

#### Scenario: Bad timeline event among good ones
- **WHEN** a joined room's timeline has a valid message `A`, an event that raises an error, and a valid message `B`, with `next_batch` `s2`
- **THEN** `A` and `B` are in the room's timeline, no sync error is reported, the sync token is `s2`, and the next sync starts right away

#### Scenario: Non-object entry in an events array
- **WHEN** a joined room's timeline `events` array holds the number `42` and a valid message
- **THEN** the valid message is applied and the sync is successful

#### Scenario: Bad global account data event
- **WHEN** a global `account_data` event raises an error and a later `m.push_rules` event in the same list is valid
- **THEN** the push rules are replaced

### Requirement: Failing rooms are isolated during sync
When processing one room of `rooms.invite`, `rooms.join` or `rooms.leave` raises an error outside its events, the client SHALL skip the rest of that room and still process the other rooms and the remaining sections of the response. A joined room that failed SHALL still count as changed.

#### Scenario: One room fails, another applies
- **WHEN** a sync joins room `!bad:s`, whose processing raises an error outside its events, and room `!good:s` with a new message
- **THEN** `!good:s` has the message, `!bad:s` is in the changed rooms, and no sync error is reported

### Requirement: Skipped work is reported once per sync
When a sync skips events or rooms, the client SHALL show one `warn` message for that sync: `Skipped <n> event(s) that failed to process: <first error>`, where the first error names the room and, when known, the event id. For an encrypted room the error SHALL be named by its kind only. A sync that skips nothing SHALL show no such message. Skips collected before an error aborts the processing SHALL still be reported, along with the sync error.

#### Scenario: Two bad events in one sync
- **WHEN** one sync response has two events that raise errors
- **THEN** exactly one `warn` message starting with `[Neoment] Skipped 2 event(s) that failed to process: ` is shown

#### Scenario: Skips before a top-level error
- **WHEN** one event of a sync response raises an error and later the processing raises an error that is not contained to one event or one room
- **THEN** one `warn` message `[Neoment] Skipped 1 event(s) that failed to process: ...` and the sync error are both shown

#### Scenario: Bad event in an encrypted room
- **WHEN** an event of an encrypted room raises an error that quotes its content
- **THEN** the message names the room, the event id and the kind of error, and not the content

### Requirement: Errors reach the debugger when debugging
When `debug-on-error` is non-nil, an error raised while an event or room is processed SHALL enter the debugger before the per-event or per-room isolation handles it, so the debugger can show it. If the debugger returns, the isolation still catches the error.

#### Scenario: Debugging a bad event
- **WHEN** `debug-on-error` is `t` and a timeline event raises an error during a sync
- **THEN** the debugger is entered with the error before the per-event isolation handles it
- **AND** if the debugger is quit, the event is not skipped

### Requirement: Invited room non-string fields count as absent
In an invite's stripped state, the `m.room.name` `name`, `m.room.canonical_alias` `alias`, `m.room.topic` `topic` and `m.room.avatar` `url` SHALL be used only when they are strings. Any other value SHALL be treated as absent: the name stays the room id (the display name comes from members), no alias, the topic `""`, no avatar URL. Rendering the room list or room info for the invite, and saving the session, SHALL signal no error.

#### Scenario: Invite with a non-string name and alias
- **WHEN** an invite's stripped state has `m.room.name` with `name` `5` and `m.room.canonical_alias` with `alias` `{"a": 1}`, and a `join` member `@bob:s` with displayname `Bob`
- **THEN** the name counts as absent, so the invited room keeps its room id as its name and its display name, taken from its members, is `Bob`; it has no alias, and rendering the room list signals no error

#### Scenario: Invite with a non-string topic
- **WHEN** an invite's stripped state has `m.room.topic` with `topic` `5` or `["x"]`
- **THEN** the invited room's topic is `""`, and rendering room info and saving the session signal no error

#### Scenario: Invite with a non-string avatar url
- **WHEN** an invite's stripped state has `m.room.avatar` with `url` `5` or `{"a": 1}`
- **THEN** the invited room has no avatar url, and rendering room info and saving the session signal no error

### Requirement: Knocked rooms
For each room in `rooms.knock`, the client SHALL record the room as knocked, with a display name read from `knock_state.events`: the non-empty `m.room.name`, else the canonical alias (or first `alt_aliases` entry), else the room id. A knocked room SHALL NOT become a joined or invited room and SHALL NOT appear in the room list. Whether a room id is knocked, and the list of knocked room ids, SHALL be queryable by other features.

#### Scenario: Knock arrives in sync
- **WHEN** a sync has `!club:s` in `rooms.knock` with an `m.room.name` of `Club`
- **THEN** `!club:s` is knocked with name `Club`, and no joined or invited room `!club:s` exists

#### Scenario: Knock without name or alias
- **WHEN** a sync has `!club:s` in `rooms.knock` with empty `knock_state.events`
- **THEN** `!club:s` is knocked with name `!club:s`

### Requirement: Knocked state cleared
A knocked room SHALL stop being knocked when it arrives in `rooms.invite` (the knock was accepted), `rooms.join` or `rooms.leave`. Invited and joined rooms SHALL then be processed as usual. A knocked room in `rooms.leave` that is not otherwise known SHALL NOT be created and SHALL NOT open the removal dialog.

#### Scenario: Knock accepted
- **WHEN** knocked room `!club:s` arrives in `rooms.invite`
- **THEN** `!club:s` is no longer knocked and appears as an invited room

#### Scenario: Joined after a knock
- **WHEN** knocked room `!club:s` arrives in `rooms.join`
- **THEN** `!club:s` is no longer knocked and appears as a joined room

#### Scenario: Knock withdrawn or refused
- **WHEN** knocked room `!club:s` arrives in `rooms.leave`
- **THEN** `!club:s` is no longer knocked, no room `!club:s` is created and no acknowledgement dialog is shown

### Requirement: Refused knock message
Outside the initial sync, when a knocked room arrives in `rooms.leave` and the user's last `leave` or `ban` membership event in it was sent by another user, the client SHALL show the message `Your knock on <name> was declined`, or `Your knock on <name> was declined and you were banned` when that event's membership is `ban`, where `<name>` is the knocked room's name. A leave sent by the user (a withdrawn knock) SHALL show nothing.

#### Scenario: Knock declined by a moderator
- **WHEN** a non-initial sync has knocked room `Club` in `rooms.leave` with a `leave` for the user sent by `@mod:s`
- **THEN** `Your knock on Club was declined` is shown

#### Scenario: Knock declined with a ban
- **WHEN** a non-initial sync has knocked room `Club` in `rooms.leave` with a `ban` for the user sent by `@mod:s`
- **THEN** `Your knock on Club was declined and you were banned` is shown

#### Scenario: Knock withdrawn from another client
- **WHEN** a non-initial sync has a knocked room in `rooms.leave` with a `leave` for the user sent by the user
- **THEN** no message is shown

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

### Requirement: Wait for the encryption helper
The next sync request SHALL be sent only after the helper stored the crypto sections of every earlier response. The wait SHALL end after 10 seconds, and at once when encryption is turned off. After a wait that ended without the answer, sync SHALL NOT wait again until the helper stored everything. Without a helper there SHALL be no wait.

#### Scenario: Acknowledged
- **WHEN** the helper answers 50 ms after a sync response was processed
- **THEN** the next sync request is sent after that answer, not before

#### Scenario: No helper
- **WHEN** no helper is installed, or encryption is off
- **THEN** the next sync request is sent at once

#### Scenario: Helper never answers
- **WHEN** the helper does not answer
- **THEN** the next sync request is sent 10 seconds after the first wait began, and later ones without waiting

#### Scenario: Helper dies
- **WHEN** the helper exits before it answers and is ready again 2 seconds later
- **THEN** it is sent the same crypto sections again, and the next sync request follows its answer

#### Scenario: Sync stopped during the wait
- **WHEN** the user stops sync, logs out or quits during the wait
- **THEN** no sync request is sent when the wait ends

### Requirement: Sync loop ends with its session
When the session is replaced or ends, its sync loop SHALL end, together with a request in flight, a wait for the encryption helper or a scheduled retry. It SHALL NOT hold back the loop of another session, and that loop SHALL start only when its login or restore completes.

#### Scenario: Account changed during a request
- **WHEN** the session of `@a:s` is replaced by a login as `@b:s` while a sync request of `@a:s` is in flight
- **THEN** the first sync request of `@b:s` is sent once that login completes, and a late answer to `@a:s` changes nothing

#### Scenario: Session ends while a response is processed
- **WHEN** the client is replaced while the crypto sections of a response are written to the helper
- **THEN** the rest of the response is dropped, and the new client gets neither its rooms nor its token

#### Scenario: Client replaced without a login
- **WHEN** the client is reset during a sync request and nobody logs in
- **THEN** no further sync request is sent

#### Scenario: Account changed during the wait
- **WHEN** another account logs in during the wait
- **THEN** its sync starts and nothing of the first account is given to its helper
