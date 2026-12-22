# Spec Delta

## ADDED Requirements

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
