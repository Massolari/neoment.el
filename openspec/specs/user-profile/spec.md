# user-profile Specification

## Purpose

Lets the logged-in user see and change their own global Matrix profile (display name and avatar) from Emacs, with the keyboard only, without opening another client.

## Requirements

### Requirement: Open the profile buffer
`neoment-profile` SHALL open a buffer named `*neoment-profile*` for the logged-in user, reusing the existing one if open, in the selected window, or in the window next to the rooms list when the rooms list window is selected (however the command is invoked: `M-x`, `neoment-command`, the menu or `P`). It SHALL then fetch the profile with `GET /_matrix/client/v3/profile/<user>` and render the result. When not logged in it SHALL show `Not logged in` and open nothing.

#### Scenario: Open the profile
- **WHEN** the logged-in user `@me:s` runs `neoment-profile`
- **THEN** the `*neoment-profile*` buffer is shown in the selected window and `GET /_matrix/client/v3/profile/%40me%3As` is requested

#### Scenario: Open from the rooms list window
- **WHEN** the rooms list side window is selected and the user runs `M-x neoment-profile`
- **THEN** the profile buffer is shown in the window next to the rooms list, that window is selected, and the rooms list window still shows the rooms list

#### Scenario: Not logged in
- **WHEN** no session is active and the user runs `neoment-profile`
- **THEN** `Not logged in` is shown and no profile buffer is created

#### Scenario: Open twice
- **WHEN** the profile buffer is already open and the user runs `neoment-profile` again
- **THEN** the same buffer is shown and the profile is fetched again

### Requirement: Profile buffer layout
The buffer SHALL show, in this order: a `─`-framed centred title `Profile`; the avatar (16×8, GUI) with `Avatar [o] open with attachment handler`, or `No image`; `User ID: <user>`; `Display name: <name>`, or `Display name: (none)`; and one hint line per action key: `[n] set display name`, `[a] set avatar`, `[A] remove avatar`. Before the first fetch returns it SHALL show `Loading profile…` in place of the name and avatar lines.

#### Scenario: Profile with a name and avatar
- **WHEN** the profile fetch returns displayname `Me` and an `mxc://` avatar_url
- **THEN** the buffer shows `User ID: @me:s`, `Display name: Me` and `Avatar [o] open with attachment handler`

#### Scenario: Profile without name or avatar
- **WHEN** the profile fetch returns neither displayname nor avatar_url
- **THEN** the buffer shows `Display name: (none)` and `No image`

#### Scenario: Loading
- **WHEN** the profile buffer is opened and the fetch has not returned yet
- **THEN** the buffer shows the title, `User ID: <user>` and `Loading profile…`

### Requirement: Profile buffer without a session
When no session is active (for example after a logout or a client reset), the profile buffer SHALL show only the title and `Not logged in`, nothing of the previous account.

#### Scenario: Rendered with no session
- **WHEN** the profile buffer is rendered and no session is active
- **THEN** it shows the title and `Not logged in`, and no user id, display name or action hints

### Requirement: Profile buffer keys
The profile buffer SHALL bind, each to a named interactive command acting on the logged-in user regardless of point: `n` set display name, `a` set avatar, `A` remove avatar, `o` open avatar, `z` zoom avatar, `g` refresh, `q` quit, `?` key help. Every action SHALL be usable with the keyboard alone.

#### Scenario: Help
- **WHEN** the user presses `?` in the profile buffer
- **THEN** the list of profile-mode bindings is shown

#### Scenario: Refresh
- **WHEN** the user presses `g` in the profile buffer
- **THEN** the profile is fetched again and the buffer re-rendered with the result

#### Scenario: Refresh when not logged in
- **WHEN** no session is active and the user presses `g` in the profile buffer
- **THEN** `Not logged in` is shown, no request is sent, and the buffer shows `Not logged in`

### Requirement: Profile fetch errors
When the profile fetch fails, the user SHALL see `Error loading profile: <error>` with the server's error message, and the buffer SHALL keep the values it showed before. If nothing was loaded yet it SHALL show `Profile could not be loaded [g] retry` in place of the loading line. A new fetch (opening the profile again or `g`) SHALL forget that failure and show `Loading profile…` until it returns.

#### Scenario: Refresh fails
- **WHEN** the buffer shows `Display name: Me` and a refresh fails with a network error
- **THEN** `Error loading profile: <error>` is shown and the buffer still shows `Display name: Me`

#### Scenario: First fetch fails
- **WHEN** the first profile fetch fails with HTTP 500
- **THEN** `Error loading profile: HTTP 500` is shown and the buffer shows `Profile could not be loaded [g] retry`

#### Scenario: Retry after a failed first fetch
- **WHEN** the buffer shows `Profile could not be loaded [g] retry` and the user presses `g`
- **THEN** the buffer shows `Loading profile…` until the new fetch returns

### Requirement: Set display name
`n` in the profile buffer and the command `neoment-profile-set-display-name` SHALL read a new display name from the minibuffer, pre-filled with the current name, then `PUT /_matrix/client/v3/profile/<user>/displayname` with `{"displayname": <name>}`. Leading and trailing whitespace SHALL be trimmed. A name equal to the current one SHALL show `Display name unchanged` and send nothing.

#### Scenario: Rename
- **WHEN** the current name is `Me` and the user presses `n`, edits the prompt to `New Me` and confirms
- **THEN** `{"displayname":"New Me"}` is PUT to the displayname endpoint and, on success, `Display name set to New Me` is shown and the buffer shows `Display name: New Me`

#### Scenario: Unchanged name
- **WHEN** the user presses `n` and confirms the pre-filled name unchanged
- **THEN** `Display name unchanged` is shown and no request is sent

#### Scenario: Standalone command
- **WHEN** no profile buffer is open and the user runs `neoment-profile-set-display-name` and enters `New Me`
- **THEN** the display name is set without opening the profile buffer

### Requirement: Clear display name
An empty (or whitespace-only) display name SHALL ask `Remove your display name?` with default No. Yes SHALL PUT `{"displayname": ""}` and on success show `Display name removed`; No SHALL show `Operation canceled` and send nothing.

#### Scenario: Confirm clearing
- **WHEN** the user enters an empty name and answers yes
- **THEN** `{"displayname":""}` is PUT, `Display name removed` is shown, and the buffer shows `Display name: (none)`

#### Scenario: Decline clearing
- **WHEN** the user enters an empty name and answers no
- **THEN** `Operation canceled` is shown and no request is sent

### Requirement: Set avatar
`a` in the profile buffer and the command `neoment-profile-set-avatar` SHALL read an existing file with file-name completion, upload it to the media repository, then `PUT /_matrix/client/v3/profile/<user>/avatar_url` with `{"avatar_url": <mxc>}` and show `Avatar updated`. A missing file SHALL show `File does not exist: <file>`; a file whose mime type is not `image/*` SHALL show `Not an image file: <file>`. Neither SHALL upload anything.

#### Scenario: Set an avatar
- **WHEN** the user presses `a` and picks `~/me.png`
- **THEN** the file is uploaded, its `mxc://` URL is PUT as `avatar_url`, `Avatar updated` is shown and the buffer shows the new avatar

#### Scenario: Not an image
- **WHEN** the user picks `~/notes.txt`
- **THEN** `Not an image file: <path>` is shown and nothing is uploaded

#### Scenario: Upload refused
- **WHEN** the upload fails with `M_TOO_LARGE` and message `File too large`
- **THEN** `Error uploading avatar: File too large` is shown, no avatar_url is PUT, and the buffer keeps the old avatar

### Requirement: Remove avatar
`A` in the profile buffer and the command `neoment-profile-remove-avatar` SHALL ask `Remove your avatar?` with default No. Yes SHALL PUT `{"avatar_url": ""}` and on success show `Avatar removed`; No SHALL show `Operation canceled`. When the profile is known to have no avatar it SHALL show `No avatar to remove` without asking.

#### Scenario: Remove the avatar
- **WHEN** the profile has an avatar and the user presses `A` and answers yes
- **THEN** `{"avatar_url":""}` is PUT, `Avatar removed` is shown and the buffer shows `No image`

#### Scenario: No avatar
- **WHEN** the profile buffer shows `No image` and the user presses `A`
- **THEN** `No avatar to remove` is shown and nothing is asked or sent

### Requirement: Profile change errors
A refused display name or avatar change SHALL show `Error setting display name: <error>`, `Error setting avatar: <error>` or `Error removing avatar: <error>`, with the server's error message, and SHALL leave the buffer and the local name caches unchanged.

#### Scenario: Changes disabled by the admin
- **WHEN** the displayname PUT fails with `M_FORBIDDEN` and message `Changing display name is disabled`
- **THEN** `Error setting display name: Changing display name is disabled` is shown and the buffer still shows the old name

### Requirement: Local name update after a rename
After a successful display name change, the user's global display name SHALL be the new name (or none) at once. In every joined room where the user's stored name equals the previous profile display name (as loaded from the server before the change, or the cached global name when none was loaded), it SHALL become the new name; other room names, such as room nicknames, are kept, even when the cached global name is one of them. A later member event from sync SHALL still replace these names.

#### Scenario: Rooms list header and rooms follow the rename
- **WHEN** the global name and the name in `!a:s` are `Me`, the name in `!b:s` is `Captain`, and the user sets `New Me`
- **THEN** before any sync, the rooms list header and `!a:s` show `New Me`, and `!b:s` still shows `Captain`

#### Scenario: The cached global name is a room nickname
- **WHEN** the loaded profile name is `Me`, the name in `!a:s` is `Me`, the name in `!nick:s` is the nickname `Captain`, the cached global name is `Captain` (from the newest live member event), and the user sets `New Me`
- **THEN** `!a:s` shows `New Me` and `!nick:s` still shows `Captain`

#### Scenario: Sync still wins
- **WHEN** after the rename a sync delivers a member event for the user in `!a:s` with displayname `Other`
- **THEN** the user's name in `!a:s` is `Other`

### Requirement: Avatar actions in the profile buffer
`o` SHALL open the avatar with the attachment handler (origin `avatar`, named after the user's display name, or user id when there is none), or show `No avatar image to open`. `z` SHALL toggle the avatar between 16×8 and the zoomed size used by the room info buffer, or show `No avatar image to zoom`. Only `mxc://` avatars are downloaded.

#### Scenario: Open the avatar
- **WHEN** the profile has an `mxc://` JPEG avatar, the display name is `Me`, and the user presses `o`
- **THEN** the attachment handler gets a file named `Me.jpg` with origin `avatar`

#### Scenario: No avatar to open
- **WHEN** the profile has no avatar and the user presses `o`
- **THEN** `No avatar image to open` is shown

### Requirement: Close the profile buffer
`q` SHALL kill the profile buffer and close its window if opening the buffer created that window, otherwise show the window's previous buffer. `neoment-quit` SHALL kill the profile buffer like other Neoment buffers.

#### Scenario: Quit the profile
- **WHEN** the user presses `q` in the profile buffer
- **THEN** the profile buffer is killed

#### Scenario: Quit Neoment
- **WHEN** the profile buffer is open and the user runs `neoment-quit`
- **THEN** the profile buffer is killed

### Requirement: Profile responses after a reset
A profile fetch or change response that arrives after the client was reset (logout, login, session expiry or quit) SHALL have no effect: it SHALL NOT render, change the local name caches, or show a message. A standalone command's prompt that was waiting for the profile fetch SHALL NOT appear when the client was reset before it runs. On a reset the fetched profile SHALL be forgotten and an open profile buffer re-rendered to show `Not logged in`.

#### Scenario: Late response after logout
- **WHEN** a displayname PUT is in flight, the user logs out, and the response then arrives
- **THEN** no name cache is changed and no message is shown

#### Scenario: Profile buffer after logout
- **WHEN** the profile buffer shows `@me:s` and the client is reset
- **THEN** the buffer shows `Not logged in` and no longer shows the user id or display name

### Requirement: Profile command access
`neoment-profile` SHALL be autoloaded and reachable from the key `P` in the rooms list, from the `neoment-command` subcommand `profile`, and from an entry `P` labelled `Profile` in the Settings column of the Neoment menu.

#### Scenario: Menu entry
- **WHEN** the user opens the Neoment menu and presses `P`
- **THEN** the profile buffer opens

#### Scenario: Subcommand
- **WHEN** the user picks `profile` in `neoment-command`
- **THEN** the profile buffer opens

### Requirement: Room profile target room
`neoment-set-room-display-name`, `neoment-set-room-avatar` and `neoment-reset-room-avatar` SHALL be autoloaded and act on the room of the current room buffer or room info buffer, whatever line point is on. Elsewhere they SHALL show `Not in a room buffer`; in an invited or previewed room, `Only available in joined rooms`; without a session, `Not logged in`. Nothing is read or sent in those cases.

#### Scenario: From the room info buffer
- **WHEN** point is on the `Room ID:` line of the room info buffer of the joined room `!r:s` and the user runs `neoment-set-room-display-name`
- **THEN** the name prompt for `!r:s` is read

#### Scenario: Outside a room
- **WHEN** the user runs `neoment-set-room-avatar` from the rooms list
- **THEN** `Not in a room buffer` is shown and no file is read

#### Scenario: Invited room
- **WHEN** the user runs `neoment-set-room-display-name` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown and nothing is sent

### Requirement: Set room display name
`neoment-set-room-display-name` SHALL read `Display name in <room>: `, pre-filled with the user's current name in that room (room name, else global name, else nothing). The trimmed answer SHALL be sent as the `displayname` of the user's `m.room.member` state in that room, see Room member event update. An answer equal to the current room name SHALL show `Display name unchanged` and send nothing. On success it SHALL show `Display name in <room> set to <name>`.

#### Scenario: Set a nickname
- **WHEN** the user's name in `Dev` is `Me` and they enter `Captain`
- **THEN** a `PUT /_matrix/client/v3/rooms/<Dev id>/state/m.room.member/<encoded user id>` is sent with `displayname` `Captain`, and `Display name in Dev set to Captain` is shown

#### Scenario: Unchanged
- **WHEN** the user's name in `Dev` is `Captain` and they enter ` Captain `
- **THEN** `Display name unchanged` is shown and nothing is sent

### Requirement: Reset room display name
An empty answer to the room name prompt SHALL ask `Use your profile name in <room>? `. On yes it SHALL fetch the global profile (`GET /_matrix/client/v3/profile/<user>`) and send its display name as the room `displayname`, or send the member content without `displayname` when the profile has none, then show `Display name in <room> reset to your profile name`. On no it SHALL show `Operation canceled` and send nothing.

#### Scenario: Reset to the profile name
- **WHEN** the user's name in `Dev` is `Captain`, the profile name is `Me`, the user enters an empty name and confirms
- **THEN** the profile is fetched and the member event is sent with `displayname` `Me`

#### Scenario: Reset declined
- **WHEN** the user enters an empty name and answers no
- **THEN** `Operation canceled` is shown and nothing is sent

### Requirement: Set room avatar
`neoment-set-room-avatar` SHALL read `Avatar image for <room>: ` with file name completion limited to directories and image files. A missing file SHALL show `File does not exist: <file>` and a non-image file `Not an image file: <file>`. Otherwise the file SHALL be uploaded and its `mxc://` URL sent as the room `avatar_url`, see Room member event update, then `Avatar in <room> updated` is shown. A failed upload SHALL show `Error uploading avatar: <error>` and send no member event.

#### Scenario: Set a room avatar
- **WHEN** the user picks `/tmp/me.png` for `Dev` and the upload returns `mxc://s/abc`
- **THEN** the member event of `Dev` is sent with `avatar_url` `mxc://s/abc` and `Avatar in Dev updated` is shown

#### Scenario: Upload fails
- **WHEN** the upload of the chosen image fails
- **THEN** `Error uploading avatar: <error>` is shown and no member event is sent

### Requirement: Reset room avatar
`neoment-reset-room-avatar`, and `neoment-set-room-avatar` with a prefix argument, SHALL ask `Use your profile avatar in <room>? `. On yes it SHALL fetch the global profile and send its `avatar_url` as the room `avatar_url`, or the member content without `avatar_url` when the profile has none, then show `Avatar in <room> reset to your profile avatar`. On no it SHALL show `Operation canceled`.

#### Scenario: Reset with a prefix argument
- **WHEN** the user runs `C-u M-x neoment-set-room-avatar` in `Dev`, confirms, and the profile avatar is `mxc://s/global`
- **THEN** no file is read and the member event of `Dev` is sent with `avatar_url` `mxc://s/global`

### Requirement: Room avatar already the profile avatar
A confirmed avatar reset SHALL show `Already using your profile avatar` and send nothing when the current member event's `avatar_url` already equals the profile avatar (both absent counts as equal).

#### Scenario: Already the profile avatar
- **WHEN** the member event in `Dev` has `avatar_url` `mxc://s/global`, equal to the profile avatar, and the user confirms the reset
- **THEN** `Already using your profile avatar` is shown and no member event is sent

### Requirement: Room member event update
Each room name or avatar change SHALL first fetch the user's current member event with `GET /_matrix/client/v3/rooms/<room>/state/m.room.member/<user>`, then `PUT` that content back with only `displayname` or `avatar_url` replaced (or removed for a reset to an empty profile value). Every other field, `membership` included, SHALL be kept as fetched.

#### Scenario: Avatar kept on rename
- **WHEN** the current member event of `Dev` is `{"membership":"join","displayname":"Me","avatar_url":"mxc://s/a"}` and the user sets the room name `Captain`
- **THEN** the PUT content is `{"membership":"join","displayname":"Captain","avatar_url":"mxc://s/a"}`

#### Scenario: Name kept on avatar change
- **WHEN** the current member event of `Dev` has `displayname` `Captain` and the user sets a room avatar
- **THEN** the PUT content still has `displayname` `Captain`

### Requirement: Room profile only for a joined membership
When the fetched member event's `membership` is not `join`, or the fetch fails with `M_NOT_FOUND`, the room name or avatar change SHALL show `Error setting display name in <room>: you are not joined` or `Error setting avatar in <room>: you are not joined`, send no member event and change no local name, so that a stale local room state never joins the room again.

#### Scenario: Left the room meanwhile
- **WHEN** the user sets the room name `Captain` in `Dev`, and the fetched member event is `{"membership":"leave"}` because they left from another client
- **THEN** `Error setting display name in Dev: you are not joined` is shown and no PUT is sent

#### Scenario: No member event
- **WHEN** the member event fetch for `Dev` fails with `M_NOT_FOUND`
- **THEN** `Error setting display name in Dev: you are not joined` is shown and no PUT is sent

### Requirement: Room profile errors
A failed member event fetch, profile fetch or member event PUT SHALL show `Error setting display name in <room>: <error>` or `Error setting avatar in <room>: <error>`, with the server's error message (for example an `M_FORBIDDEN` from the room's power levels), and SHALL change no local name. A response that arrives after a client reset SHALL have no effect and show nothing.

#### Scenario: Forbidden by power levels
- **WHEN** the member event PUT fails with `M_FORBIDDEN` and message `You don't have permission`
- **THEN** `Error setting display name in Dev: You don't have permission` is shown and the user's name in `Dev` is unchanged

#### Scenario: Late response after logout
- **WHEN** a room name PUT is in flight, the user logs out, and the response then arrives
- **THEN** no name is changed and no message is shown

### Requirement: Local room name update
After a successful room name change, the user's name in that room SHALL be the new name at once, before any sync, keeping the stored timestamp so a later member event from sync still replaces it. Other rooms and the global name SHALL be unchanged. An open room info buffer of that room SHALL re-render.

#### Scenario: Timeline and room info follow
- **WHEN** the user's name in `Dev` is `Me`, in `Ops` is `Me`, and they set `Captain` in `Dev`
- **THEN** before any sync, `Dev` shows `Captain`, `Ops` shows `Me`, and the rooms list header still shows the global name

### Requirement: Room profile commands document the global override
The docstrings of the room name and room avatar commands SHALL say that a later global profile change makes the server overwrite the room name or avatar in every room.

#### Scenario: Docstring
- **WHEN** the user runs `describe-function` on `neoment-set-room-display-name`
- **THEN** the documentation mentions that changing the global profile replaces the room name
