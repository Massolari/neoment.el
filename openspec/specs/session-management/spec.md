# session-management Specification

## Purpose

Keeps a Matrix session alive across Emacs restarts and token expiry. It saves and restores credentials and a compact cache, refreshes tokens safely, detects an expired session, and handles logout and cache clearing.

## Requirements

### Requirement: Session files
The client SHALL save credentials in `<user-emacs-directory>/neoment/data.json` (`user_id`, `homeserver`, `device_id`, `access_token`, `refresh_token`, `expires_at`, `refresh`, `last_save`), with the file mode given in "Private data files". It SHALL also save `ui_state.json` and `oauth_clients.json` there, and `cache.json` plus `media/` in a cache directory. A saved session without a `device_id` SHALL be restored with the id `emacs-matrix-client`.

#### Scenario: Credentials file permissions
- **WHEN** the session is saved
- **THEN** `data.json` exists with the mode given in "Private data files"

#### Scenario: Session of an earlier version
- **WHEN** a saved session has the `device_id` `emacs-matrix-client`
- **THEN** it is restored with that id and stays logged in

### Requirement: Compact room cache
`cache.json` SHALL hold `sync_token`, `invited_rooms`, `knocked_rooms` and `rooms`. Each room in `invited_rooms` SHALL keep only id, name, alias, topic, members, avatar_url and inviter. `knocked_rooms` SHALL map each knocked room id to its name. Each room in `rooms` SHALL keep only the fields listed in "Compact joined room fields", with only its last message; its `events`, `pending_events` and `typing` SHALL be empty, `is_tracked` SHALL be false, and `prev_batch` SHALL NOT be saved.

#### Scenario: Room with many messages saved
- **WHEN** a tracked room with 50 loaded messages is saved
- **THEN** the cached room contains exactly one message and `is_tracked` is false

#### Scenario: Saved invited room fields
- **WHEN** an invited room is saved
- **THEN** the cached invited room has exactly the keys id, name, alias, topic, members, avatar_url and inviter

#### Scenario: Knocked rooms survive a restart
- **WHEN** knocked room `!club:s` named `Club` is saved and the cache is loaded into a new client
- **THEN** `!club:s` is knocked with name `Club` in the new client

#### Scenario: Cache written before knocking existed
- **WHEN** a cache without `knocked_rooms` is loaded
- **THEN** it loads without error and no room is knocked

#### Scenario: Cache written before invites kept their inviter
- **WHEN** a cache whose invited rooms have no `inviter` is loaded
- **THEN** it loads without error and those invited rooms have no inviter

### Requirement: Compact joined room fields
Each room in the `rooms` of `cache.json` SHALL have exactly the fields listed in the Saved room fields scenario: the room's identity, display, unread, receipt, summary and room state fields, and the per-session `events`, `pending_events`, `typing` and `is_tracked`.

#### Scenario: Saved room fields
- **WHEN** a joined room is saved
- **THEN** the cached room has exactly the fields id, name, explicit_name, aliases, tombstone, avatar_url, topic, messages, last_activity, unread_activity, is_direct, is_favorite, is_lowpriority, space_rooms, members, unread_notifications, unread_highlights, joined_member_count, unread, read_receipt, receipts, fully_read, fully_read_ts, summary, power_levels, creators, creators_known, room_type, join_rules, room_version, history_visibility, guest_access, canonical_alias, predecessor, pinned_events, encrypted, image_packs, call_members, events, pending_events, typing and is_tracked; `events`, `pending_events` and `typing` are empty, `is_tracked` is false, and there is no `prev_batch` key

### Requirement: Cached fully-read marker
The cached room SHALL hold `fully_read` and, when the timestamp of that event is known (from its loaded, pending or remembered event, else the kept timestamp), `fully_read_ts`. Loading it SHALL restore both, with the timestamp tied to the loaded `fully_read`. A cache without `fully_read_ts`, or with a null or non-numeric value, SHALL load with no kept timestamp and SHALL NOT signal an error. `fully_read_ts` without `fully_read` SHALL be ignored.

#### Scenario: Fully-read timestamp survives a restart
- **WHEN** a room whose `fully_read` is the reaction `$r` with kept timestamp 09:05 is saved and loaded again
- **THEN** the loaded room has `fully_read` `$r` and keeps 09:05 as its timestamp, so the room counts as read when its unread activity is at or before 09:05

#### Scenario: Timestamp known only from the loaded event
- **WHEN** a room whose `fully_read` is the loaded reaction `$r` sent at 09:05, with no kept timestamp, is saved and loaded again
- **THEN** the cached room has `fully_read_ts` 09:05 and the loaded room keeps it for `$r`

#### Scenario: No kept timestamp
- **WHEN** a room whose `fully_read` event's timestamp is not known is saved
- **THEN** the cached room has `fully_read` and a null `fully_read_ts`

#### Scenario: Older cache without the field
- **WHEN** a `cache.json` written before this change holds `fully_read` `$r` and no `fully_read_ts`
- **THEN** the room loads with `fully_read` `$r` and no kept timestamp

### Requirement: Cached message key
The cached message SHALL be keyed by its effective id (the original event id, also for an edited message). Loading the cache SHALL store each message under the effective id of the loaded message, whatever key the file uses, so caches written with an edit's id as key load correctly.

#### Scenario: Edited last message survives a restart
- **WHEN** a room whose last message `$o` was edited by `$oe` is saved and loaded again
- **THEN** the cached message is keyed by `$o`, the loaded room finds it by `$o`, and it keeps its edited content and `edit_data`

#### Scenario: Cache written with the edit's id as key
- **WHEN** `cache.json` holds a message under the key `$oe` whose `edit_data.id` is `$o`
- **THEN** the loaded room stores the message under `$o`

### Requirement: Save cadence
The session SHALL be saved on login, after every 10th successful sync, and after every token refresh, when `neoment-save-session` is non-nil. The save after a sync SHALL happen when the next sync request may be sent, so after the wait for the encryption helper.

#### Scenario: Saving disabled
- **WHEN** `neoment-save-session` is nil and login succeeds
- **THEN** `data.json` and `cache.json` are not written (`oauth_clients.json` may still be written)

#### Scenario: Tenth sync with a helper
- **WHEN** the tenth sync response is processed and the helper then stores its crypto sections
- **THEN** the session is saved once, after that, with the token of the tenth response

### Requirement: Session restore
Restore SHALL need an `access_token`. If there is no `refresh_token` and `last_save` is older than 7 days, it SHALL show `Session data is expired, please log in again` and fall back to normal login. With a refresh token, it SHALL restore regardless of age and show `Matrix session restored for <user_id>`.

#### Scenario: Old session without refresh token
- **WHEN** `data.json` has no refresh token and `last_save` is 8 days old
- **THEN** the session is not restored and the login prompt appears

#### Scenario: Old session with refresh token
- **WHEN** `data.json` has a refresh token and `last_save` is 30 days old
- **THEN** the session is restored

### Requirement: Proactive token refresh
Before each authenticated request, the client SHALL refresh first when a `refresh_token` and `expires_at` exist and fewer than 60 s remain. Only one refresh SHALL run at a time. Concurrent requests MUST wait for that refresh and get its result. The refresh SHALL time out after 30 s.

#### Scenario: Concurrent requests near expiry
- **WHEN** three requests are issued 30 s before expiry
- **THEN** exactly one refresh request is sent and all three proceed with the new token

### Requirement: Refresh methods
A legacy session (no `refresh` record) SHALL `POST /_matrix/client/v3/refresh` with `{refresh_token}`. An OAuth session SHALL POST form-encoded `grant_type=refresh_token`, `refresh_token`, `client_id` to its `token_endpoint`. The client SHALL keep the old refresh token when the response leaves it out, and set `expires_at` from `expires_in`.

#### Scenario: Refresh without rotated token
- **WHEN** the refresh response contains `access_token` and `expires_in` but no `refresh_token`
- **THEN** the previous refresh token is kept

### Requirement: Handling M_UNKNOWN_TOKEN
On `401 M_UNKNOWN_TOKEN`, the client SHALL resend once if the token changed since the request was sent. With a refresh token, it SHALL refresh and resend once, whatever `soft_logout` says, since some servers do not set it for an expired token. When the refused token came from a refresh less than 60 seconds ago, it SHALL NOT refresh again and the session SHALL be treated as expired. Without a refresh token the session SHALL be treated as expired.

#### Scenario: Soft logout
- **WHEN** a request fails with `M_UNKNOWN_TOKEN` and `soft_logout: true`
- **THEN** the client refreshes and retries that request exactly once

#### Scenario: Expired token without soft logout
- **WHEN** a request fails with `M_UNKNOWN_TOKEN` without `soft_logout` and the refresh succeeds
- **THEN** the request is resent with the new token and the session and its encryption keys are kept

#### Scenario: New token refused as well
- **WHEN** the refresh succeeds and requests with the new token fail with `M_UNKNOWN_TOKEN` too
- **THEN** no second refresh is sent, the session expires and the encryption keys are kept

### Requirement: Refresh failure handling
On a permanent refresh failure (4xx other than 408/429), the client SHALL re-read `data.json` and adopt a different refresh token stored there for the same homeserver, user and device. If there is none, the session expires. Transient failures (network, 5xx, 408, 429) MUST NOT end the session.

#### Scenario: Token rotated by another instance
- **WHEN** refresh returns 400 and `data.json` holds a different refresh token for the same user, homeserver and device
- **THEN** that token is adopted and the session continues

#### Scenario: Tokens of another device
- **WHEN** refresh returns 400 and `data.json` holds tokens of the same user with another `device_id`
- **THEN** they are not adopted and the session expires

#### Scenario: Transient refresh failure
- **WHEN** refresh fails with 503
- **THEN** the session stays active and the next request tries to refresh again

### Requirement: Session expiry
When the session expires, the client SHALL stop sync, delete the saved session, reset the client and show `Session expired, please log in again` exactly once, even when many requests fail at the same moment.

#### Scenario: Many failures at once
- **WHEN** five in-flight requests of a session without a refresh token all fail with a non-soft `M_UNKNOWN_TOKEN`
- **THEN** the expiry message is shown once

### Requirement: Stale responses discarded
Responses to sync, refresh, or push-rule requests that a previous client instance issued (before logout or re-login) MUST NOT change the current client state.

#### Scenario: Response after logout
- **WHEN** a sync response arrives after the user logged out
- **THEN** it is discarded

### Requirement: Logout
`neoment-logout` SHALL ask `Are you sure you want to log out?\nAll saved data will be lost.` (default No; No → `Operation canceled`). An OAuth session that has a `revocation_endpoint` SHALL revoke its refresh token (RFC 7009). Other sessions SHALL `POST /_matrix/client/v3/logout`. On success it SHALL stop sync, delete `data.json`, `cache.json` and `ui_state.json`, reset the client and show `Logout successful`. On failure it SHALL show `Logout failed: <error>`.

#### Scenario: Confirmed logout keeps OAuth clients
- **WHEN** the user confirms logout and the server accepts it
- **THEN** session, cache and UI state files are deleted, and `oauth_clients.json` is kept

### Requirement: Clear cache
`neoment-clear-cache` SHALL delete `cache.json` and show `Neoment cache removed (<n>KB)`, or `No cache file found to remove` when the file does not exist.

#### Scenario: No cache file
- **WHEN** `cache.json` does not exist
- **THEN** `No cache file found to remove` is shown

### Requirement: Access token confidentiality
The access token MUST never appear in a URL. The `Authorization` header MUST be sent only to URLs that start with `<homeserver>/`.

#### Scenario: Third-party URL
- **WHEN** a request goes to a URL outside the homeserver
- **THEN** no `Authorization` header is sent

### Requirement: Quit Neoment
`neoment-quit` SHALL stop the sync loop, cancel Neoment's pending timers, delete the processes Neoment started, and kill every Neoment buffer without asking for confirmation. It SHALL show `Neoment closed` when done. It MUST NOT log out or delete `data.json`, `cache.json` or `ui_state.json`, and it MUST NOT contact the server. It SHALL work when not logged in or when nothing is open.

#### Scenario: Quit while syncing
- **WHEN** the user runs `neoment-quit` while the sync loop runs and room, rooms list and compose buffers are open
- **THEN** sync is stopped, all those buffers are killed, and `Neoment closed` is shown

#### Scenario: Session kept
- **WHEN** the user quits and later runs `neoment`
- **THEN** the saved session is restored without a login prompt

#### Scenario: Unsent compose text
- **WHEN** a compose buffer holds unsent text and the user runs `neoment-quit`
- **THEN** the buffer is killed without a confirmation prompt

#### Scenario: Nothing to quit
- **WHEN** the user runs `neoment-quit` while logged out with no Neoment buffers
- **THEN** no error occurs and `Neoment closed` is shown

### Requirement: Quit stops helper processes and timers
`neoment-quit` SHALL delete a running audio playback process and a running desktop notification process, cancel the pending UI render timer, hide and delete the media popup, and cancel a pending login (the SSO listener and its timer, or OAuth device polling). No Neoment timer or process SHALL remain after it returns.

#### Scenario: Audio playing
- **WHEN** an attachment is playing in `mpv` and the user runs `neoment-quit`
- **THEN** the `mpv` process and its `*neoment-mpv*` buffer are gone

#### Scenario: Audio player open
- **WHEN** the audio player is playing a voice message and the user runs `neoment-quit`
- **THEN** the `mpv` process, its control connection and the `*neoment-player*` buffer are gone, and its control socket directory is deleted

#### Scenario: Login pending
- **WHEN** an SSO login waits for the browser, or an OAuth device login is polling, and the user runs `neoment-quit`
- **THEN** the SSO listener and its timer, or the polling timer, are gone

#### Scenario: Render pending
- **WHEN** a UI render is scheduled and the user runs `neoment-quit`
- **THEN** the render does not run afterwards and no buffer is recreated

#### Scenario: Popup shown
- **WHEN** a reaction popup is shown and the user runs `neoment-quit`
- **THEN** the popup buffer is gone and its animated image no longer plays

### Requirement: Quit from the room list
Pressing `Q` in the room list SHALL ask `Quit Neoment? ` (default No) and run `neoment-quit` only on a yes. `neoment-quit` itself SHALL NOT ask.

#### Scenario: Confirmed
- **WHEN** the user presses `Q` in the room list and answers yes
- **THEN** `neoment-quit` runs

#### Scenario: Declined
- **WHEN** the user presses `Q` in the room list and answers no
- **THEN** `Operation canceled` is shown and sync, buffers and processes are left untouched

### Requirement: Quit command access
`neoment-quit` SHALL be reachable from the Neoment menu and from the `neoment-command` subcommand `quit`.

#### Scenario: Subcommand
- **WHEN** the user picks `quit` in `neoment-command`
- **THEN** `neoment-quit` runs

### Requirement: Cache without unread activity
When a cached room has no `unread_activity` key, as in a cache written by an older version, the restored room SHALL use its `last_activity` as unread activity. A null `unread_activity` SHALL restore as no unread activity.

#### Scenario: Cache from an older version
- **WHEN** a cached room has `last_activity` but no `unread_activity`
- **THEN** the restored room's unread activity equals its last activity

#### Scenario: Room without unread activity
- **WHEN** a room with last activity but no unread activity is saved and restored
- **THEN** the restored room has no unread activity and stays read

### Requirement: Per-account caches cleared on client reset
Whenever the client is reset (login, logout, session expiry, session restore, or a failed login), the client SHALL forget all cached replied messages, all display-name fetches it marked as in flight, and all display-name retry times. A reply or display-name response requested by the previous client that arrives after the reset MUST NOT add, change or remove any entry of the new client's caches.

#### Scenario: Reply preview after switching accounts
- **GIVEN** account A loaded the replied event `$e` in room `!r:s` and its preview is cached
- **WHEN** the user logs out, logs in as account B, and B receives a reply to `$e` in `!r:s`
- **THEN** the replied event is fetched again with B's session, and the reply shows a placeholder until that fetch returns

#### Scenario: Session expiry clears replies
- **WHEN** the session expires while reply previews are cached
- **THEN** no reply preview remains cached after the reset

#### Scenario: Late reply response from the previous client
- **WHEN** a replied-event fetch started before a reset returns after it
- **THEN** the reply cache of the new client is unchanged

#### Scenario: Late display-name response does not drop a new fetch
- **GIVEN** the previous client started fetching the display name of `@u:s`, then the client was reset, and the new client started its own fetch for `@u:s`
- **WHEN** the previous client's response arrives
- **THEN** the new client's fetch is still marked in flight, and no second fetch for `@u:s` starts while it is pending

#### Scenario: Retry times cleared
- **WHEN** a display-name fetch failed transiently and the client is then reset
- **THEN** the new client fetches that name without waiting for the previous cooldown

### Requirement: Cached room name
A cached room's `explicit_name` SHALL be its explicit name, or null when it has none. A name derived from an alias MUST NOT be stored as `explicit_name`. `name` SHALL still be written, holding the explicit name or the room id, so older versions can read the cache. A cached room without the `explicit_name` key (written by an earlier version) SHALL take its explicit name from `name`, unless `name` equals the room id or one of the room's cached aliases.

#### Scenario: Unnamed room survives a restart
- **WHEN** a room without an explicit name and with alias `#old:s` is saved and loaded again, and then a canonical alias event sets the alias to `#new:s`
- **THEN** the cached room's `explicit_name` is null, its `name` is the room id, and the loaded room's display name becomes `#new:s`

#### Scenario: Legacy cache with an alias-derived name
- **WHEN** `cache.json` holds a room with `name` `#old:s`, aliases `["#old:s"]` and no `explicit_name`
- **THEN** the loaded room has no explicit name, and a later alias change to `#new:s` makes its display name `#new:s`

#### Scenario: Legacy cache with an explicit name
- **WHEN** `cache.json` holds a room with `name` `Dev`, aliases `["#dev:s"]` and no `explicit_name`
- **THEN** the loaded room's explicit name is `Dev`

### Requirement: Cached invited member names
Loading an invited room from `cache.json` SHALL keep a member's saved name only when it is a string. Any other saved name SHALL be replaced by that member's id, so a cache written by an earlier version cannot make the invited room's display name signal an error.

#### Scenario: Stale non-string member name in the cache
- **WHEN** `cache.json` holds an invited room `!i:s` with no name or alias and members `{"@bob:s": 5, "@carol:s": "Carol"}`, and the cache is loaded
- **THEN** the loaded room's display name is `@bob:s, Carol`, and no error is signaled

#### Scenario: Well-formed member names survive a restart
- **WHEN** an invited room with joined member `@bob:s` named `Bob I` is saved and loaded again
- **THEN** the display name of `@bob:s` in that room is still `Bob I`

### Requirement: Cached member receipts
The cached room SHALL hold `receipts`, an object from thread (`main` or a root id) to an object from user id to `{event_id, ts, event_ts}`, `ts` and `event_ts` being null when unknown. The current user's receipts stored locally when sent and not yet echoed by the server SHALL NOT be saved. Loading it SHALL restore every member receipt. A cache without `receipts`, or with entries that are not well formed, SHALL load the room with those receipts missing and SHALL NOT signal an error.

#### Scenario: Receipts survive a restart
- **WHEN** a room where Bob's main receipt is on `$a` with ts 1000 is saved and loaded again
- **THEN** Bob's main receipt is on `$a` with ts 1000, and it is shown under `$a` once the room is opened and `$a` is loaded

#### Scenario: Cache from an older version
- **WHEN** `cache.json` holds a room without `receipts`
- **THEN** the room loads with no member receipts and no error

#### Scenario: Local receipt not saved
- **WHEN** the user's threaded receipt was just sent and is only stored locally, and the room is saved and loaded again
- **THEN** the loaded room has no receipt of the current user for that thread, and other members' receipts are kept

### Requirement: Cached reaction shortcodes
The cached message SHALL keep the reaction shortcodes it records, and loading it SHALL restore them. A cache written without reaction shortcodes SHALL load with none recorded and SHALL NOT signal an error.

#### Scenario: Shortcode survives a restart
- **WHEN** a room whose last message has a reaction keyed `mxc://s/a` with shortcode `:party:` is saved and loaded again
- **THEN** the loaded message records the shortcode `:party:` for `mxc://s/a`

#### Scenario: Older cache without shortcodes
- **WHEN** a `cache.json` written before this change, with a reaction keyed `mxc://s/a` and no shortcodes, is loaded
- **THEN** the message loads with its reaction and no shortcode recorded

### Requirement: Quit ends network requests and connections
`neoment-quit` SHALL end every HTTP request Neoment has in flight, including requests url.el sends to follow a redirect, and close every connection Neoment opened to the homeserver, including connections kept open for reuse between requests, with either HTTP backend. A request waiting for a token refresh SHALL NOT be sent afterwards. A pooled connection that another package's request is using at that moment, and that package's buffer, SHALL be left alone.

#### Scenario: Requests in flight
- **WHEN** a sync request and other requests, such as a room history request and a media download, are in flight, with their host names already looked up, and the user runs `neoment-quit`
- **THEN** none of their processes is live once `neoment-quit` returns

#### Scenario: Idle keep-alive connection
- **WHEN** the `url.el` backend is used, a request to the homeserver has finished and its connection is kept open for reuse, and the user runs `neoment-quit`
- **THEN** that connection is closed once `neoment-quit` returns

#### Scenario: Redirected request
- **WHEN** the `url.el` backend follows a redirect for a request and the user runs `neoment-quit` before the redirected request ends
- **THEN** the redirected request's connection and buffer are gone, and a redirected download writes no file

#### Scenario: Connection used by another package
- **WHEN** another package's `url-retrieve` reuses a pooled connection that Neoment opened, and the user runs `neoment-quit` while that request is in flight
- **THEN** the connection and the other package's buffer stay live

#### Scenario: Request waiting for a token refresh
- **WHEN** the access token is stale, a request waits for its refresh, and the user runs `neoment-quit`
- **THEN** the refresh request is ended and the waiting request is never sent

### Requirement: Requests ended by quit have no effect
Results of requests ended by `neoment-quit` SHALL be discarded: no message SHALL be shown for them, no buffer SHALL be created or redrawn, and no state SHALL change. Requests sent after quit, such as by running `neoment` again, SHALL behave normally.

#### Scenario: Aborted callbacks are silent
- **WHEN** `neoment-quit` ends requests that were in flight
- **THEN** no error message is shown for them, no Neoment buffer is created or redrawn, and the sync loop is not restarted

#### Scenario: Restart after quit
- **WHEN** the user runs `neoment-quit` and then `neoment` in the same Emacs session
- **THEN** new requests are sent and their callbacks run normally

#### Scenario: Restart after quit during pending work
- **WHEN** the user runs `neoment-quit` while a token refresh, a media download, a display name fetch or a reply fetch is in flight, and then runs `neoment` in the same Emacs session
- **THEN** a request needing a fresh token starts a new refresh and is sent, and the media, display name and replied event are fetched again when needed

### Requirement: Cached power levels
Each cached room in `cache.json` SHALL also hold `power_levels`, `creators` and `creators_known`, and restoring the session SHALL bring them back. Unknown power levels SHALL be saved as `null`. Empty but known power levels SHALL stay known after a restore. A cached room without a `power_levels` key SHALL load with unknown power levels, and one without a `creators_known` key SHALL load with unknown creators.

#### Scenario: Power levels survive a restart
- **WHEN** a room with power levels `{events_default: 50}` is saved and the session is restored
- **THEN** the restored room has power levels `{events_default: 50}` and the user at level 0 cannot send `m.room.message`

#### Scenario: Empty power levels survive a restart
- **WHEN** a room with empty but known power levels is saved and the session is restored
- **THEN** the restored room's power levels are known and empty, and opening it sends no power-levels request

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `power_levels` key
- **THEN** the restored room's power levels are unknown

#### Scenario: Cache without known creators
- **WHEN** a cached room has `power_levels` but no `creators_known` key
- **THEN** the restored room's power levels are known and its creators are unknown, so opening it fetches `m.room.create`

#### Scenario: Creators survive a restart
- **WHEN** a version 12 room with creators `@a:s` is saved and the session is restored
- **THEN** the restored room's creators are `@a:s` and are known

### Requirement: Ending a request never waits for a name lookup
When a request ends early, because of `neoment-quit`, `neoment-sync-stop` or its timeout, while the host name of its connection is still being looked up, the client SHALL NOT wait for the lookup. The request's buffer SHALL be gone at once, the request SHALL NOT be sent, and its connection SHALL be closed when the connection attempt succeeds or fails, without a TLS handshake and without asking about a certificate. Quitting Emacs meanwhile SHALL NOT ask for confirmation because of that connection.

#### Scenario: Quit while the name server does not answer
- **WHEN** the `url.el` backend is used, a request is waiting for a name server that does not answer, and the user runs `neoment-quit`
- **THEN** `neoment-quit` returns without waiting for the name server, and Emacs stays responsive

#### Scenario: Timeout while the name server does not answer
- **WHEN** the `url.el` backend is used and a request reaches its timeout while its host name is still being looked up
- **THEN** the request fails with a timeout error and Emacs stays responsive

#### Scenario: Lookup ends while the request is being ended
- **WHEN** the host name lookup ends at the same moment as the request is ended
- **THEN** Emacs does not hang

#### Scenario: Lookup ends after the request was ended
- **WHEN** a request was ended during its lookup and its connection is then established or fails
- **THEN** the connection is closed, no HTTP request is sent over it, no message is shown and no callback runs

#### Scenario: Lookup of an HTTPS server ends after the request was ended
- **WHEN** a request to a homeserver whose certificate is not trusted was ended during its lookup and its connection is then established
- **THEN** the connection is closed without a TLS handshake and the user is not asked about the certificate

### Requirement: Ending a request does not send it again
When a request ends early, because of `neoment-quit`, `neoment-sync-stop` or its timeout, the client SHALL NOT send that request again and SHALL NOT open a new connection for it, including when the request was using a connection kept open from an earlier request.

#### Scenario: Quit during a request on a reused connection
- **WHEN** the `url.el` backend is used, a sync request is in flight on a connection kept open from an earlier request, and the user runs `neoment-quit`
- **THEN** the connection is closed and no new connection to the homeserver is opened

#### Scenario: Stop sync during a request on a reused connection
- **WHEN** the `url.el` backend is used, a sync request is in flight on a connection kept open from an earlier request, and `neoment-sync-stop` runs
- **THEN** the connection is closed, the request's buffer is gone and no new connection to the homeserver is opened

#### Scenario: Timeout of a request on a reused connection
- **WHEN** the `url.el` backend is used and a request on a connection kept open from an earlier request reaches its timeout
- **THEN** the request fails with a timeout error, the connection is closed and no new connection is opened for that request

### Requirement: Ending a request ends its redirects
When a `url.el` request that was redirected ends early, because of `neoment-sync-stop` or its timeout, the connections and buffers of the whole redirect chain SHALL be gone. A download that reached its timeout SHALL NOT write its file, even when its response arrives later.

#### Scenario: Timeout of a redirected request
- **WHEN** the `url.el` backend follows a redirect for a request and the request reaches its timeout before the redirected request ends
- **THEN** the request fails with a timeout error, and the redirected request's connection and buffer are gone

#### Scenario: Response after the timeout of a download
- **WHEN** a download reaches its timeout and the response arrives while its timeout error is being handled
- **THEN** no file is written

### Requirement: Stopping sync ends only the sync request
`neoment-sync-stop` SHALL end the sync request in flight, including one that was sent after a token refresh or sent again because the server rejected the access token. It SHALL NOT end another request, of Neoment or of another package, that now uses the connection of an earlier sync request. It SHALL NOT end a token refresh, even one the sync request started. A sync request that still waits for a token refresh when `neoment-sync-stop` runs SHALL NOT be sent.

#### Scenario: Old connection used by another request
- **WHEN** the server rejected the access token of a sync request, another request reuses its connection while the token is refreshed, and `neoment-sync-stop` runs
- **THEN** that other request is not interrupted

#### Scenario: Stop after a token refresh
- **WHEN** a sync request is in flight that was sent after a token refresh, or sent again after the server rejected the access token, and `neoment-sync-stop` runs
- **THEN** that request is ended

#### Scenario: Stop during a token refresh another request waits for
- **WHEN** a sync request started a token refresh, a message being sent waits for the same refresh, and `neoment-sync-stop` runs
- **THEN** the refresh goes on, the message is sent when it ends, and the sync request is never sent

#### Scenario: Stop and start during the token refresh
- **WHEN** a sync request waits for a token refresh, and sync is stopped and started again
- **THEN** no second refresh is started, and one sync request is sent when the refresh ends

### Requirement: Cached moderation levels
Cached power levels SHALL include the `invite`, `kick`, `ban` and `redact` levels, and restoring the session SHALL bring them back. Cached power levels without a `redact` key (from an older version) SHALL load as unknown, so they are fetched again when the room is opened.

#### Scenario: Moderation levels survive a restart
- **WHEN** a room with power levels `{kick: 75, ban: 100}` is saved and the session is restored
- **THEN** the restored room's `kick` level is 75 and its `ban` level is 100

#### Scenario: Cache without moderation levels
- **WHEN** a cached room's `power_levels` has `state_default` but no `redact` key
- **THEN** the restored room's power levels are unknown, and opening the room fetches them

### Requirement: Cached join rules and room version
Each cached room in `cache.json` SHALL also hold `join_rules` (the rule and its allowed spaces, or `null` when unknown) and `room_version` (or `null`), and restoring the session SHALL bring them back. A cached room without a `join_rules` key SHALL load with unknown join rules. A cached room without a `room_version` key SHALL load with unknown creators, so that its create event is fetched again on open.

#### Scenario: Join rules survive a restart
- **WHEN** a room with join rule `restricted` allowing `!space:s` and room version `10` is saved and the session is restored
- **THEN** the restored room has join rule `restricted` allowing `!space:s` and room version `10`

#### Scenario: Cache without join rules
- **WHEN** a cached room has no `join_rules` key
- **THEN** the restored room's join rules are unknown

#### Scenario: Cache without a room version
- **WHEN** a cached room has `creators_known` true and `room_type` but no `room_version` key
- **THEN** the restored room's creators are unknown, so opening it fetches `m.room.create`

### Requirement: Cached history visibility
Each cached room SHALL hold `history_visibility`, the room's history visibility string or `null` when unknown, and restoring the session SHALL bring it back. A cached room without the key, or with a value that is not a string, SHALL load with an unknown history visibility.

#### Scenario: History visibility survives a restart
- **WHEN** a room with history visibility `invited` is saved and the session is restored
- **THEN** the restored room's history visibility is `invited`

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `history_visibility` key
- **THEN** the restored room's history visibility is unknown

### Requirement: Cached published addresses
Each cached room in `cache.json` SHALL hold `canonical_alias`, the room's main address (or `null`) and alternative addresses, or `null` when unknown, and restoring the session SHALL bring them back. A cached room without the key SHALL load with unknown published addresses. The local addresses and the room directory visibility SHALL NOT be cached.

#### Scenario: Published addresses survive a restart
- **WHEN** a room with main address `#dev:s` and alternative `#d:s` is saved and the session is restored
- **THEN** the restored room has main address `#dev:s` and alternative `#d:s`

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `canonical_alias` key
- **THEN** the restored room's published addresses are unknown and its `aliases` are still restored

#### Scenario: Directory visibility not cached
- **WHEN** a room known to be in the room directory is saved and the session is restored
- **THEN** the restored room's directory visibility is unknown

### Requirement: Cached guest access
Each cached room SHALL hold `guest_access`, the room's guest access string or `null` when unknown, and restoring the session SHALL bring it back. A cached room without the key, or with a value that is not a string, SHALL load with an unknown guest access.

#### Scenario: Guest access survives a restart
- **WHEN** a room with guest access `can_join` is saved and the session is restored
- **THEN** the restored room's guest access is `can_join`

#### Scenario: Cache without guest access
- **WHEN** a cached room has no `guest_access` key
- **THEN** the restored room's guest access is unknown

### Requirement: Cached notification levels
Cached power levels SHALL include the `notifications` levels, and restoring the session SHALL bring them back. Cached power levels without a `notifications` key (from an older version) SHALL load as unknown, so they are fetched again when the room or its room info is opened.

#### Scenario: Notification levels survive a restart
- **WHEN** a room with power levels `{notifications: {room: 100}}` is saved and the session is restored
- **THEN** the restored room's `room` notification level is 100

#### Scenario: Cache without notification levels
- **WHEN** a cached room's `power_levels` has `state_default` and `redact` but no `notifications` key
- **THEN** the restored room's power levels are unknown, and opening the room fetches them

### Requirement: Cached room predecessor
Each cached room SHALL hold `predecessor`: the predecessor's `room_id`, plus its `event_id` and `sender` when known, or `null` when the room has none. Restoring the session SHALL bring it back. A cached tombstone SHALL keep its sender. A cached room without a `predecessor` key SHALL load with unknown creators, so its create event is fetched again on open.

#### Scenario: Predecessor survives a restart
- **WHEN** a room with predecessor `!old:s`, event `$tomb`, sender `@admin:s` is saved and the session is restored
- **THEN** the restored room has predecessor `!old:s`, event `$tomb`, sender `@admin:s`

#### Scenario: Tombstone sender survives a restart
- **WHEN** a room tombstoned by `@admin:s` with replacement `!new:s` is saved and the session is restored
- **THEN** the restored tombstone has replacement `!new:s` and sender `@admin:s`

#### Scenario: Cache from an older version
- **WHEN** a cached room has `creators_known` true, `room_type` and `room_version`, but no `predecessor` key
- **THEN** the restored room's creators are unknown, so opening it fetches `m.room.create`

### Requirement: Cached pinned events
Each cached room SHALL hold `pinned_events`, the list of pinned event ids in order (an empty array when there are none), and restoring the session SHALL bring it back. A cached room without the key, or with a value that is not a list, SHALL load with no pinned events.

#### Scenario: Pins survive a restart
- **WHEN** a room with pinned events `$a`, `$b` is saved and the session is restored
- **THEN** the restored room's pinned events are `$a`, `$b`

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `pinned_events` key
- **THEN** the restored room has no pinned events, until a sync, the pinned list or a pin toggle brings them

### Requirement: Private data directories
The client SHALL create the data directory `<user-emacs-directory>/neoment/`, its `cache/` directory and the media directory `cache/media/` with mode 0700. When Neoment writes a file into one of them or uses the media directory, and that directory or a data directory above it has another mode, the client SHALL set it to 0700. The client SHALL NOT change the mode of `<user-emacs-directory>` itself.

#### Scenario: Fresh save
- **WHEN** the session is saved and no `neoment/` directory exists
- **THEN** `neoment/` and `neoment/cache/` exist with mode 0700

#### Scenario: Directories from an older version
- **WHEN** `neoment/` and `neoment/cache/` exist with mode 0755 and the session is saved
- **THEN** both have mode 0700

#### Scenario: Media directory
- **WHEN** the media directory is used and does not exist yet
- **THEN** `neoment/cache/media/` exists with mode 0700, and `neoment/` and `neoment/cache/` have mode 0700

#### Scenario: Emacs directory left alone
- **WHEN** `<user-emacs-directory>` has mode 0755 and the session is saved
- **THEN** `<user-emacs-directory>` still has mode 0755

### Requirement: Private data files
Every file the client writes in its data directories, `data.json`, `cache.json`, `ui_state.json` and `oauth_clients.json`, SHALL have mode 0600 after the write, including a file that existed with another mode. When the file system rejects a mode change (for example on Windows), the client SHALL still write the file and SHALL NOT signal an error.

#### Scenario: Session and cache files
- **WHEN** the session is saved
- **THEN** `data.json` and `cache.json` have mode 0600

#### Scenario: UI state and OAuth client files
- **WHEN** the fold state of the room list is saved and an OAuth client id is saved
- **THEN** `ui_state.json` and `oauth_clients.json` have mode 0600

#### Scenario: Cache from an older version
- **WHEN** `cache.json` exists with mode 0644 and the session is saved
- **THEN** `cache.json` has mode 0600

#### Scenario: Mode change rejected
- **WHEN** the file system signals an error when the mode of `cache.json` is changed and the session is saved
- **THEN** `cache.json` holds the new cache and no error is signalled

### Requirement: Cached ignored users
`cache.json` SHALL also hold `ignored_users`, the list of ignored user ids, saved and loaded with the rest of the cache. A cache without `ignored_users` SHALL load with the ignored list unknown (see `ignored-users`).

#### Scenario: Ignored users survive a restart
- **WHEN** `@b:s` is ignored, the cache is saved and loaded into a new client
- **THEN** `@b:s` is ignored in the new client

#### Scenario: Cache written before ignoring existed
- **WHEN** a cache without `ignored_users` is loaded
- **THEN** it loads without error and the ignored list is unknown

### Requirement: Cached room encryption
Each cached joined room SHALL hold `encrypted`: `true` when the room is encrypted, `false` when it is known to be unencrypted, and `null` when unknown. Restoring the session SHALL bring the value back. A cached room without an `encrypted` key, or with a value that is not a boolean, SHALL load with unknown encryption.

#### Scenario: Encrypted room survives a restart
- **WHEN** an encrypted room is saved and the session is restored
- **THEN** the restored room is encrypted

#### Scenario: Unencrypted room survives a restart
- **WHEN** a room known to be unencrypted is saved and the session is restored
- **THEN** the restored room is unencrypted and previewing a link in it sends no encryption request

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `encrypted` key
- **THEN** the restored room's encryption is unknown

### Requirement: Cached call members
Each cached joined room SHALL hold `call_members`, an object from call member state key to expiry time in ms (`{}` when there are none). Restoring the session SHALL bring back the entries that have not expired. A cached room without the key, or with a value that is not an object, SHALL load with no call members. Entries whose value is not a number SHALL be dropped.

#### Scenario: Running call survives a restart
- **WHEN** a room with a call member expiring in one hour is saved and the session is restored
- **THEN** the restored room has an active call

#### Scenario: Expired entry on restore
- **WHEN** a cached room's only call member expired before the session is restored
- **THEN** the restored room has no active call

#### Scenario: Cache from an older version
- **WHEN** a cached room has no `call_members` key
- **THEN** the restored room has no active call

### Requirement: Cached poll
The cached message SHALL keep its poll data (kind, `max_selections`, answers, recorded responses and recorded ends) under a `poll` key, null for a message without a poll, and loading it SHALL restore the same tally. The relations load state SHALL NOT be saved, nor the responses and ends recorded locally that the server has not sent back yet. A cache without a `poll` key, or with one that is not an object, SHALL load the message with no poll and no error.

#### Scenario: Poll survives a restart
- **WHEN** a room whose last message is a disclosed poll with answers `a` and `b` and one response for `b` is saved and loaded again
- **THEN** the loaded message has the same question, answers and kind, and its tally gives `b` 1 vote

#### Scenario: Load state not cached
- **WHEN** a room whose last message is a poll with loaded relations is saved and loaded again
- **THEN** the loaded poll's relations are not marked as loaded

#### Scenario: Local records not cached
- **WHEN** a room whose last message is a poll with a vote still being sent is saved
- **THEN** the saved poll has no record of that vote

#### Scenario: Older cache without polls
- **WHEN** a `cache.json` written before this change is loaded
- **THEN** its messages load with no poll data and no error

### Requirement: Cached encrypted message
The cached message SHALL record under `is_undecryptable` whether it comes from an encrypted event or shows an encrypted edit, reaction or poll vote. Such a message SHALL be saved without text, attachment, mentions, reactions, poll and edit, whether or not it was decrypted, and loading it SHALL give a placeholder, with the placeholder text that applies at that moment. A cache without the key SHALL load the message as a normal one and SHALL NOT signal an error.

#### Scenario: Placeholder survives a restart
- **WHEN** a room whose last message is encrypted is saved and the session is restored
- **THEN** the restored message is still a placeholder

#### Scenario: Older cache
- **WHEN** a cached message has no `is_undecryptable` key
- **THEN** it loads as a normal message

#### Scenario: Helper installed since then
- **WHEN** a placeholder was saved without the helper installed and is loaded after installing it
- **THEN** its text no longer says that encryption support is not installed

#### Scenario: Decrypted message
- **WHEN** the last message of a room was decrypted to `secret`, edited and reacted to, and the session is saved
- **THEN** the cached message has its original event id, sender and timestamp and `is_undecryptable` true, and `cache.json` does not hold `secret`, the edited text or the reaction

#### Scenario: Redacted message
- **WHEN** the last message of a room was encrypted and then redacted, and the session is saved
- **THEN** it is saved and restored as a redacted message

### Requirement: Encryption keys deleted with the session
After a successful logout or account deactivation, or when the server reports that the session no longer exists, the client SHALL stop the encryption helper and then delete the whole key store of that user and device. If the deletion fails, an error SHALL name the directory and the session SHALL still end.

#### Scenario: Logout
- **WHEN** the user logs out and the server accepts it
- **THEN** no helper runs and the key store directory is gone, with SQLite's side files

#### Scenario: Refused logout
- **WHEN** the logout request fails
- **THEN** the helper keeps running and the key store is kept

#### Scenario: Helper uninstalled
- **WHEN** a key store exists, the helper program is no longer found, and the user logs out
- **THEN** the key store is deleted

#### Scenario: Another account's keys
- **WHEN** `@a:s` logs out and a key store of `@b:s` exists
- **THEN** the key store of `@b:s` is kept

#### Scenario: Removed session with a refresh token
- **WHEN** a request and then the token refresh fail with `M_UNKNOWN_TOKEN` without `soft_logout`
- **THEN** the session expires and the key store is deleted

### Requirement: Session that no longer exists
The client SHALL take `M_UNKNOWN_TOKEN` without `soft_logout: true`, or `invalid_grant` for an OAuth refresh, as the server's report that the session no longer exists. When there is a refresh token, only the answer to a refresh SHALL count.

#### Scenario: Access token refused
- **WHEN** a request of a session with a refresh token fails with `M_UNKNOWN_TOKEN` without `soft_logout`
- **THEN** the encryption keys are not deleted before a refresh was answered

### Requirement: Encryption keys kept otherwise
The key store SHALL be kept, and used again by the next session of the same user and device, after `neoment-quit`, an Emacs exit, a restart, a soft logout, and a session that ended for any other reason, such as an unclear refresh failure or a new access token that is refused as well. When the session expires while another Emacs uses the key store, it SHALL be kept too, but a logout SHALL delete it. A token refresh SHALL NOT disturb the running helper.

#### Scenario: Soft logout
- **WHEN** the session expires with `soft_logout: true` and no refresh is possible, and the user logs in again with the same device id
- **THEN** the same device keys are used

#### Scenario: Refused by a proxy
- **WHEN** a token refresh fails with a 403 that has no Matrix error code
- **THEN** the session expires and the key store is kept

#### Scenario: Keys used by another Emacs
- **WHEN** the helper could not open the key store because another Emacs uses it, and the session expires
- **THEN** the key store is kept

#### Scenario: Token refreshed
- **WHEN** the access token is refreshed while the helper runs
- **THEN** the same helper keeps running

### Requirement: Quit stops the encryption helper
`neoment-quit` SHALL stop the encryption helper and cancel a scheduled restart, so no helper process remains after it returns, and SHALL keep the key store. When Emacs exits in any way, the helper SHALL end too, and it SHALL NOT make Emacs ask for confirmation.

#### Scenario: Quit
- **WHEN** a helper runs and the user runs `neoment-quit`
- **THEN** no helper process is live, no message about a crash is shown, and the key store is kept

#### Scenario: Helper that does not answer
- **WHEN** the helper does not exit when asked and the user runs `neoment-quit`
- **THEN** it is killed after at most 2 seconds

#### Scenario: Emacs killed
- **WHEN** Emacs dies without running its exit hooks
- **THEN** the helper ends by itself

### Requirement: Saved files stay deleted
When a session ends, an answer to an earlier request SHALL NOT save it again, also when it arrives while the client waits for the encryption helper to exit.

#### Scenario: Refresh answered during logout
- **WHEN** the user logs out, and a token refresh is answered while the encryption helper is exiting
- **THEN** `data.json` does not exist afterwards

### Requirement: Saved sync token and encryption
While the encryption helper has not stored the crypto sections of a response, the `sync_token` written to `cache.json` SHALL be the one that response was requested with, or null for the first sync. The crypto sections themselves SHALL NOT be saved.

#### Scenario: Token refresh before the answer
- **WHEN** a response to `since=s1` with `next_batch` `s2` is processed, and the session is saved for a token refresh before the helper answered
- **THEN** `cache.json` has the token `s1`

#### Scenario: Emacs dies before the answer
- **WHEN** Emacs is killed after that save and started again
- **THEN** the first sync uses `since=s1`, so the server sends the to-device events of `s2` again

#### Scenario: Encryption turned off
- **WHEN** the helper is given up while sections wait, and the session is then saved
- **THEN** `cache.json` has the newest token
