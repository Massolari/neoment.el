# device-management Specification

## Purpose

Lets the user see every session (device) logged in to the account, rename them, and log out the ones they no longer use, all from one keyboard-driven buffer.

## Requirements

### Requirement: Sessions buffer
`neoment-devices` SHALL show the buffer `*neoment: sessions*` next to the room list and load the sessions with `GET /_matrix/client/v3/devices`. While loading it SHALL show `Loading…`; when the request fails it SHALL show `Could not load sessions: <error>; press g to try again`. Not logged in, it SHALL show `Not logged in` and open no buffer. When the buffer exists it SHALL be shown again and reloaded.

#### Scenario: Open the buffer
- **WHEN** the user is logged in and runs `neoment-devices`
- **THEN** `*neoment: sessions*` is shown and `GET /_matrix/client/v3/devices` is sent

#### Scenario: Load failure
- **WHEN** the devices request fails with HTTP 500
- **THEN** the buffer shows `Could not load sessions: HTTP 500; press g to try again`

#### Scenario: Not logged in
- **WHEN** the user is not logged in and runs `neoment-devices`
- **THEN** `Not logged in` is shown and no sessions buffer is created

### Requirement: Sessions buffer after logout
After a client reset (logout, account switch) an open sessions buffer SHALL drop its sessions, marks and pending replies and show `Not logged in`, so no key acts on another account's sessions. Refreshing while not logged in SHALL send nothing.

#### Scenario: Logout with the buffer open
- **WHEN** sessions are listed and marked and the client is reset, then the earlier load's reply arrives and the user presses `d` and `x`
- **THEN** the buffer shows `Not logged in`, nothing is marked, the reply is ignored and no `delete_devices` request is sent

### Requirement: Session lines
Each session SHALL have one line: a mark column (`*` when marked, else a space), the display name (`Unnamed session` when it has none), the device id, the last seen time as `YYYY-MM-DD HH:MM` local time (`never` when unknown) and the last seen IP (`-` when unknown). The current session's line SHALL also read `(this session)`. Control characters in server text SHALL be shown as spaces. Each line SHALL carry its device id so every key acts on the line at point.

#### Scenario: Line contents
- **WHEN** the server lists device `ABC` named `Laptop` last seen from `10.0.0.1`
- **THEN** its line shows `Laptop`, `ABC`, the formatted last seen time and `10.0.0.1`

#### Scenario: Missing fields
- **WHEN** a device has no display name, no `last_seen_ts` and no `last_seen_ip`
- **THEN** its line shows `Unnamed session`, `never` and `-`

#### Scenario: Name with a newline
- **WHEN** a device's display name is `Evil\nname`
- **THEN** its line shows `Evil name` and the session still takes one line

#### Scenario: Current session label
- **WHEN** the client's device id is `emacs-matrix-client` and the server lists it
- **THEN** that line reads `(this session)` and no other line does

### Requirement: Session order
The current session SHALL be the first line. The other sessions SHALL follow by `last_seen_ts`, newest first; sessions without a last seen time SHALL come last, and ties SHALL be ordered by device id. The header line SHALL show the keys, preceded by the number of sessions once a load succeeded.

#### Scenario: Order
- **WHEN** the server lists `OLD` (seen 2026-01-01), the current session, `NEW` (seen 2026-12-01) and `NONE` (never seen)
- **THEN** the lines are, in order, the current session, `NEW`, `OLD`, `NONE`

### Requirement: Point kept on reload
Refreshing or re-rendering the buffer SHALL keep point on the line of the same device id; when that device is gone, point SHALL stay on the same line number. Marks of sessions still listed SHALL survive a reload; marks of sessions no longer listed SHALL be dropped.

#### Scenario: Refresh keeps point
- **WHEN** point is on `NEW` and the user presses `g`
- **THEN** after the reload point is on `NEW`

#### Scenario: Logged-out session disappears
- **WHEN** point is on `NEW`, the second line, and `d` logs it out
- **THEN** after the reload point is on the second line, now `OLD`

#### Scenario: Removed session loses its mark
- **WHEN** `OLD` is marked and a reload no longer lists it
- **THEN** no mark refers to `OLD`

### Requirement: Rename a session
`r` SHALL read `New name for <device>: ` with the current display name as initial input and send `PUT /_matrix/client/v3/devices/{deviceId}` with `{"display_name": NAME}`, then show `Session renamed` and reload. An empty name SHALL cancel with `Operation canceled`. The current session SHALL be renameable. A failure SHALL show `Could not rename the session: <error>`.

#### Scenario: Rename
- **WHEN** point is on `ABC` and the user presses `r` and enters `Work laptop`
- **THEN** `PUT /_matrix/client/v3/devices/ABC` is sent with `{"display_name": "Work laptop"}` and the buffer reloads

#### Scenario: Empty name
- **WHEN** the user presses `r` and enters an empty name
- **THEN** no request is sent and `Operation canceled` is shown

#### Scenario: Off a session line
- **WHEN** point is on a line without a session and the user presses `r`
- **THEN** `No session on this line` is shown and no prompt opens

### Requirement: Log out one session
`d` SHALL ask `Log out the session <name> (<device id>)? ` and on yes send `POST /_matrix/client/v3/delete_devices` with `{"devices": [ID]}`, through User-Interactive Auth, then show `Session logged out` and reload. A no SHALL show `Operation canceled`. A failure SHALL show `Could not log out the session: <error>`.

#### Scenario: Confirmed
- **WHEN** point is on `ABC`, the user presses `d` and answers yes, and the server accepts the request
- **THEN** `delete_devices` was sent with `{"devices": ["ABC"]}`, `Session logged out` is shown and the buffer reloads

#### Scenario: Declined
- **WHEN** the user presses `d` and answers no
- **THEN** no request is sent and `Operation canceled` is shown

### Requirement: Current session protected
`d` on the current session SHALL send nothing and show `This is the current session; use neoment-logout to log it out`. `m` on the current session SHALL not mark it and SHALL show `The current session cannot be marked`.

#### Scenario: Delete current session
- **WHEN** point is on the `(this session)` line and the user presses `d`
- **THEN** no prompt opens, no request is sent and the message points to `neoment-logout`

#### Scenario: Mark current session
- **WHEN** point is on the `(this session)` line and the user presses `m`
- **THEN** the line is not marked

### Requirement: Mark sessions
`m` SHALL mark the session on the line and `u` SHALL unmark it; both SHALL then move point to the next line. The mark column SHALL show `*` on marked lines.

#### Scenario: Mark and move
- **WHEN** point is on `NEW` and the user presses `m`
- **THEN** `NEW` shows `*` and point is on the next line

#### Scenario: Unmark
- **WHEN** `NEW` and `OLD` are marked, point is on `NEW` and the user presses `u`
- **THEN** `NEW` no longer shows `*`, `OLD` still does and point is on the next line

### Requirement: Log out marked sessions
`x` SHALL ask `Log out N sessions? ` and on yes send a single `POST /_matrix/client/v3/delete_devices` with every marked device id, through User-Interactive Auth, then clear the marks, show `N sessions logged out` and reload. With no marks it SHALL show `No sessions marked` and send nothing.

#### Scenario: Two marked
- **WHEN** `OLD` and `NONE` are marked and the user presses `x` and answers yes
- **THEN** exactly one `delete_devices` request is sent, with `{"devices": ["OLD", "NONE"]}`

#### Scenario: Nothing marked
- **WHEN** no session is marked and the user presses `x`
- **THEN** `No sessions marked` is shown and no request is sent

### Requirement: Sessions of an OAuth account
When the session logged in with OAuth, `d` and `x` SHALL NOT send `delete_devices`. They SHALL open `account_management_uri` of `GET /_matrix/client/v1/auth_metadata` with the first supported action: for `d` `org.matrix.device_delete` then `org.matrix.session_end`, with `device_id=ID`; for `x` `org.matrix.devices_list` then `org.matrix.sessions_list`; else the bare URI. A failed metadata request SHALL show `Could not reach the server: <error>`.

#### Scenario: Log out one session on OAuth
- **WHEN** the session is an OAuth session, the metadata lists `org.matrix.session_end`, and the user confirms `d` on `ABC`
- **THEN** the browser opens `account_management_uri` with `action=org.matrix.session_end` and `device_id=ABC`, and no `delete_devices` request is sent

#### Scenario: Stable action preferred
- **WHEN** the metadata lists both `org.matrix.session_end` and `org.matrix.device_delete` and the user confirms `d` on `ABC`
- **THEN** the browser opens `account_management_uri` with `action=org.matrix.device_delete` and `device_id=ABC`

#### Scenario: Server unreachable
- **WHEN** the metadata request fails with a network error
- **THEN** `Could not reach the server: <error>` is shown and no browser is started

#### Scenario: Action not supported
- **WHEN** the metadata lists no supported actions and the user confirms `d`
- **THEN** the browser opens the bare `account_management_uri`

#### Scenario: No account page
- **WHEN** the session is an OAuth session and the metadata has no http(s) `account_management_uri`
- **THEN** `The server did not say where to manage sessions` is shown

### Requirement: Account page opening
Opening the account page SHALL show `<What> on the page that opened, then press g to refresh`, What being `Log out the session` (`d`), `Log out the sessions` (`x`) or `Rename the session`. Over SSH, or when the browser cannot be opened, it SHALL show the URL instead.

#### Scenario: Remote session
- **WHEN** Emacs runs over SSH and an OAuth session's `d` is confirmed
- **THEN** no browser is started and the message shows the account page URL

### Requirement: Account page after a refused rename
When renaming fails on an OAuth session, the user SHALL be asked `Open the account page? `. On yes the page SHALL open with the first supported of `org.matrix.device_view` and `org.matrix.session_view` (with `device_id`), else of `org.matrix.devices_list` and `org.matrix.sessions_list`, else the bare URI.

#### Scenario: Rename refused on OAuth
- **WHEN** an OAuth session's rename request fails with `M_UNRECOGNIZED`
- **THEN** the error is shown and `Open the account page? ` is asked

#### Scenario: View action
- **WHEN** the metadata lists `org.matrix.device_view`, renaming `ABC` failed and the user answers yes
- **THEN** the browser opens `account_management_uri` with `action=org.matrix.device_view` and `device_id=ABC`

### Requirement: Sessions buffer keys
The sessions buffer SHALL bind `r`, `d`, `m`, `u`, `x`, `g` (refresh), `q` (quit window), `n`/`p` (next/previous line) and `?` (key help), in a keymap derived from `special-mode`. Replies arriving after the buffer was killed, after a newer load, or after logout SHALL have no effect.

#### Scenario: Stale reply
- **WHEN** the user presses `g` twice and the first reply arrives after the second
- **THEN** the buffer shows the second reply

### Requirement: Sessions reachable
`neoment-devices` SHALL be autoloaded and reachable from the `neoment-command` subcommand `devices` and from `D`, labelled `Sessions`, in the Session column of `neoment-menu`, next to `Log out`. `neoment-quit` SHALL kill the sessions buffer.

#### Scenario: Autoloaded
- **WHEN** Neoment is installed but not loaded and the user runs `M-x neoment-devices`
- **THEN** the command runs

#### Scenario: Subcommand
- **WHEN** the user runs `neoment-command` and picks `devices`
- **THEN** `neoment-devices` runs

#### Scenario: Menu
- **WHEN** the user opens `neoment-menu` and presses `D`
- **THEN** `neoment-devices` runs

#### Scenario: Quit
- **WHEN** the sessions buffer is open and the user runs `neoment-quit`
- **THEN** the sessions buffer is killed

### Requirement: Shared account page opening unchanged for sessions
The sessions buffer SHALL open the account page through the same account page opening used by the account management commands, and its URLs, actions, prompts and messages SHALL stay as the other requirements of this capability state, including `The server did not say where to manage sessions` and `<What> on the page that opened, then press g to refresh`.

#### Scenario: Messages kept
- **WHEN** an OAuth session confirms `d` on `ABC` and the metadata has no `account_management_uri`
- **THEN** `The server did not say where to manage sessions` is shown, not the account management wording

#### Scenario: Hint kept
- **WHEN** an OAuth session confirms `x` and the browser opens
- **THEN** `Log out the sessions on the page that opened, then press g to refresh` is shown

### Requirement: Encryption keys when sessions are removed
Logging out other sessions from the sessions buffer SHALL NOT touch this session's encryption keys. When this session is removed somewhere else, such as in another client or on the account page, its keys SHALL be deleted once the server rejects the session, as in "Encryption keys deleted with the session".

#### Scenario: Other session logged out
- **WHEN** the user logs out the session `ABC` with `d` and it is not the current one
- **THEN** the encryption helper keeps running and the key store is kept

#### Scenario: Removed from another client
- **WHEN** this session is removed in another client, and the next request, and the token refresh if there is a refresh token, answer `M_UNKNOWN_TOKEN` without `soft_logout`
- **THEN** the session expires, the helper is stopped and its key store is deleted
