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
