# room-info Specification

## Purpose

Shows a room's details (type, topic, space, status flags, links, members and avatar) in one buffer. From there the user can toggle the favourite, low-priority and direct flags, and open or zoom the avatar.

## Requirements

### Requirement: Room info buffer
The buffer SHALL be named `*neoment-room-info: <Space/Name>*`, without the room ID. When opened from a room it shows in a window to the right, 50 columns wide.

#### Scenario: Open from room
- **WHEN** the user presses `i` in a room buffer
- **THEN** the info buffer appears in a 50-column window to the right

#### Scenario: Info buffer name
- **WHEN** the user opens the information of room `!r:s`, displayed as `dev`
- **THEN** the buffer is named `*neoment-room-info: dev*`

### Requirement: Room info layout
The buffer SHALL show, in this order: a `─`-framed centred title; the avatar (16×8, GUI) or `No image`, with an open hint; `Room Type: Room|Space|Direct Message`; for a joined room, the `Room version:`, `Access:`, `History:`, `Guests:`, `Encryption:` and `My name here:` lines; `Topic:` (if any); `Space: <name>` (if any); `Status:` toggles; `── Links ──` with `Room ID:`, then the addresses (joined) or `Aliases:` (invite); the Permissions section (joined); and the members header.

#### Scenario: Favourite room
- **WHEN** the room is a favourite
- **THEN** the Favorite status renders as an active bubble with its `[a] toggle` hint, and the inactive statuses render in the comment face

#### Scenario: Invited room status
- **WHEN** the room is an invite
- **THEN** the Direct Message status line is omitted

#### Scenario: Aliases
- **WHEN** the room is an invite with alias `#dev:s`
- **THEN** the Links section lists `  - #dev:s` under `Aliases:`

#### Scenario: Avatar line of a joined room
- **WHEN** a joined room has an `mxc://` avatar
- **THEN** the avatar line reads `Room avatar [o] open [O] set [C] paste [D] remove`

#### Scenario: Joined room without avatar
- **WHEN** a joined room has no avatar
- **THEN** the avatar line reads `No image [O] set [C] paste`

#### Scenario: Joined room with an avatar that is not mxc
- **WHEN** a joined room's avatar is `https://example.org/a.png`
- **THEN** the avatar line reads `Unsupported avatar [O] set [C] paste [D] remove`

#### Scenario: Avatar downloaded after it changed
- **WHEN** the avatar download for the room info buffer finishes after the room's avatar was set to another URL or removed
- **THEN** the downloaded image is not shown

#### Scenario: Avatar line of an invite
- **WHEN** the room is an invite with an `mxc://` avatar
- **THEN** the avatar line reads `Room avatar [o] open with attachment handler`

#### Scenario: Access line of an invite
- **WHEN** the room is an invite
- **THEN** no `Access:` line is shown

#### Scenario: My name line of a joined room
- **WHEN** the room is joined
- **THEN** the `My name here:` line follows the `Encryption:` line

#### Scenario: My name line of an invite
- **WHEN** the room is an invite
- **THEN** no `My name here:` line is shown

#### Scenario: Room version line of a joined room
- **WHEN** the room is joined
- **THEN** the `Room version:` line follows the `Room Type:` line and precedes the `Access:` line

### Requirement: Members list
The members header SHALL read `── Members (<n>) ── [Tab to expand]` when collapsed and `── Members (<n>) ──` when expanded, `<n>` counting the joined members. Expanded, it lists `  - <Name> (<id>)`, with the id in the comment face, or `  - <id>` when there is no display name, followed by the member's role label when it has one, then ` (ignored)` in the comment face when the member is ignored. Members are sorted case-insensitively by display name. TAB SHALL toggle the list.

#### Scenario: Expand members
- **WHEN** the user presses TAB on a collapsed members header
- **THEN** sorted member lines appear

#### Scenario: Admin label
- **WHEN** `@a:s`, named `Alice`, has level 100 and the list is expanded
- **THEN** her line reads `  - Alice (@a:s) [Admin]`

#### Scenario: Ignored member marked
- **WHEN** `@b:s`, named `Bob`, is ignored and the list is expanded
- **THEN** his line reads `  - Bob (@b:s) (ignored)`

### Requirement: Status toggles
`a`, `l` and `d` SHALL toggle favourite, low priority and direct, re-rendering the buffer. On invited rooms they show `Cannot modify status for invited rooms`.

#### Scenario: Toggle low priority
- **WHEN** the user presses `l` on a normal room
- **THEN** the `m.lowpriority` tag is added and `<name> added to low priority` is shown

### Requirement: Avatar actions
`o` SHALL open the avatar with the attachment handler (origin `avatar`, see `media-attachments` Open mxc image, named after the room's display name), or show `No avatar image to open`. `z` SHALL toggle the avatar between 16×8 and the zoomed size, or show `No avatar image to zoom`. Only `mxc://` avatars are downloaded. `f`/`F` open the pickers.

#### Scenario: No avatar
- **WHEN** the room has no avatar and the user presses `o`
- **THEN** `No avatar image to open` is shown

#### Scenario: Open a JPEG avatar
- **WHEN** the room `Dev Room` has an `mxc://` avatar that is a JPEG and the user presses `o`
- **THEN** the attachment handler gets a file ending in `.jpg`, with `:filename` `Dev_Room.jpg`, `:mimetype` `image/jpeg` and origin `avatar`

### Requirement: Close room info
`q` in the room info buffer SHALL kill the buffer and close the window it is in, if opening the info buffer created that window. It SHALL then select the window that was selected before. If the info buffer was shown in a window that already existed, `q` SHALL kill the buffer, leave the window open, and show the buffer that window showed before.

#### Scenario: Close side window opened from room
- **WHEN** the user presses `i` in a room buffer and then `q` in the info window
- **THEN** the info buffer is killed, the 50-column window on the right is deleted, and the room window is selected and has its previous width

#### Scenario: Close info shown in an existing window
- **WHEN** the info buffer was opened in the selected window in place of the buffer shown there, and the user presses `q`
- **THEN** the info buffer is killed, the window stays open, and it shows the buffer it showed before

#### Scenario: Only window
- **WHEN** the info buffer is the only window in the frame and the user presses `q`
- **THEN** the info buffer is killed, no error occurs, and the window shows another buffer

### Requirement: Tag requests
Toggling a tag SHALL `PUT /user/<u>/rooms/<r>/tags/<tag>` with `{order:0}` or `DELETE` the same path. It shows `<name> added to favorites`/`removed from favorites` (or `low priority`). Errors show `Error adding <name> to favorites: <e>`.

#### Scenario: Tag error
- **WHEN** the tag PUT fails
- **THEN** `Error adding <name> to favorites: <e>` is shown

### Requirement: Zoomed avatar size
The avatar zoomed with `z` SHALL be no wider than the window body and no taller than the window body height minus three lines of the frame's character height, and at least one line tall, so the title line and the line after the avatar stay visible with it. The size SHALL be taken when `z` is pressed; it does not follow later window resizes.

#### Scenario: Zoomed avatar leaves room for the title and the next line
- **WHEN** the avatar is shown in a graphical window and the user presses `z`
- **THEN** the avatar's max width is the window body width
- **AND** its max height is the window body height minus three lines

#### Scenario: Zoom in a very small window
- **WHEN** the window body is at most three lines tall and the user presses `z`
- **THEN** the avatar's max height is one line

### Requirement: Member role labels
A member line SHALL end with ` [<label>]` in the role face, the label being `Creator` for a recorded creator of the room, `Admin` for level 100 or more, `Mod` for level 50 to 99, and `Level <n>` for any other level that differs from `users_default` (or 0). A member at the default level has no label. Unknown power levels give no labels.

#### Scenario: Creator label
- **WHEN** `@a:s` is a recorded creator of a version 12 room
- **THEN** the line of `@a:s` ends with `[Creator]`

#### Scenario: Custom level
- **WHEN** `users_default` is 0 and `@b:s` has level 10
- **THEN** the line of `@b:s` ends with `[Level 10]`

#### Scenario: Default member
- **WHEN** `@c:s` has no entry in `users`
- **THEN** the line of `@c:s` has no label

### Requirement: Invited and banned sections
Expanded, the member list SHALL be followed by `── Invited (<n>) ──` and `── Banned (<n>) ──`, each listing those users with the member line format and sorting, and each shown only when it has users. A hint line in the comment face, `[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite`, SHALL follow the expanded members header.

#### Scenario: Banned user listed
- **WHEN** `@b:s` is banned from the room and the list is expanded
- **THEN** a `── Banned (1) ──` section lists `@b:s`

#### Scenario: No invites
- **WHEN** nobody is invited to the room
- **THEN** no `Invited` section is shown

#### Scenario: Hint names the ignore key
- **WHEN** the member list is expanded
- **THEN** the line after the members header reads `[RET] actions [k] kick [b] ban [u] unban [P] power level [h] ignore [I] invite`

### Requirement: Member line actions
On a member, invited or banned line, `k` SHALL kick that user (revoking an invite on an invited line), `b` ban them, `u` unban them and `P` set their power level, following `room-moderation`. Off such a line, `k`, `b` and `P` SHALL read the member with `completing-read`, and `u` SHALL read a banned user. `I` SHALL invite a user, `E` set the room name and `T` set the room topic.

#### Scenario: Kick from the member line
- **WHEN** point is on the line of `@b:s` and the user presses `k`
- **THEN** the kick confirmation names `@b:s`

#### Scenario: Ban off a member line
- **WHEN** point is on the `Room ID:` line and the user presses `b`
- **THEN** a member is read with `completing-read`

#### Scenario: Unban from the banned section
- **WHEN** point is on the line of `@b:s` in the Banned section and the user presses `u`
- **THEN** `@b:s` is unbanned without a prompt for the user

#### Scenario: Kick on the banned section
- **WHEN** point is on the line of `@b:s` in the Banned section and the user presses `k` or `b`
- **THEN** `@b:s is already banned from Dev; use unban` is shown and nothing is sent

### Requirement: Member actions with RET
`RET` on a member, invited or banned line SHALL read an action with `completing-read` (`Action for <member>: `), offering only the actions that apply to that user's membership, and run the chosen one on that user. On an address line `RET` SHALL offer the address actions (see Address actions with RET). On a permission line `RET` SHALL change that permission (see Permission lines). Off such lines `RET` SHALL show `No member on this line`.

#### Scenario: Actions of a joined member
- **WHEN** the user presses `RET` on the line of another joined member who is not ignored
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level`, `Ignore`, `Report` and `Copy user id`

#### Scenario: Actions of an ignored member
- **WHEN** the user presses `RET` on the line of another joined member who is ignored
- **THEN** the actions are `Open direct message`, `Kick`, `Ban`, `Set power level`, `Unignore`, `Report` and `Copy user id`

#### Scenario: Actions of an invited user
- **WHEN** the user presses `RET` on a line of the Invited section, of a user who is not ignored
- **THEN** the actions are `Open direct message`, `Revoke invitation`, `Ban`, `Set power level`, `Ignore`, `Report` and `Copy user id`

#### Scenario: Actions of a banned user
- **WHEN** the user presses `RET` on a line of the Banned section, of a user who is not ignored
- **THEN** the actions are `Unban`, `Ignore`, `Report` and `Copy user id`

#### Scenario: Own line
- **WHEN** the user presses `RET` on their own member line
- **THEN** the actions are `Set power level` and `Copy user id`, without `Report`, `Ignore` or `Unignore`

#### Scenario: Not a member line
- **WHEN** the user presses `RET` on the `Room ID:` line
- **THEN** `No member on this line` is shown

#### Scenario: Open a direct message
- **WHEN** the user presses `RET` on the line of `@b:s` and picks `Open direct message`
- **THEN** the existing direct message with `@b:s` opens, or one is created, as with joining a user id

#### Scenario: Copy the user id
- **WHEN** the user picks `Copy user id` on the line of `@b:s`
- **THEN** `@b:s` is added to the kill ring and `Copied @b:s` is shown

#### Scenario: Report from the member line
- **WHEN** the user presses `RET` on the line of `@b:s` and picks `Report`
- **THEN** `Report @b:s to your homeserver admins? ` is asked, followed by the reason prompt of a user report (see `room-moderation`)

### Requirement: Room info members fetch and refresh
Opening the room info of a joined room SHALL fetch its members (see `room-moderation` Members fetch) and re-render when they arrive. The room info buffer SHALL also re-render after each sync that changed its room, keeping point on the same line: on the line of the same member when point was on a member line, and otherwise on the same line counted without the avatar image line, so that repeated re-renders never move point.

#### Scenario: Kicked member disappears
- **WHEN** the room info of `Dev` is open with `@b:s` listed and a sync delivers the kick of `@b:s`
- **THEN** the buffer re-renders without `@b:s` among the members

#### Scenario: Refreshes keep point with an avatar
- **WHEN** the room has an avatar image shown, point is on the `Room ID:` line and the buffer re-renders several times
- **THEN** point is still on the `Room ID:` line

### Requirement: Avatar setting keys
`O` SHALL set the room avatar from a file, `C` set it from the clipboard image and `D` remove it, following `room-moderation`. They SHALL work from any line of the buffer, except that `D` on an address line acts on the address (see Address keys).

#### Scenario: Set the avatar from the info buffer
- **WHEN** the user presses `O` on the `Room ID:` line of the room info buffer of a joined room they may change
- **THEN** `Avatar image: ` is read with file name completion

#### Scenario: Remove on an invite
- **WHEN** the user presses `D` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

#### Scenario: Remove the avatar from a non-address line
- **WHEN** the user presses `D` on the `Room ID:` line of a joined room with an avatar
- **THEN** `Remove the avatar of <room>? ` is asked

### Requirement: Access line
The `Access:` line SHALL name the room's join rule: `Public (anyone can join)` for `public`, `Invite only` for `invite`, `Ask to join` for `knock`, the space members wording of the next requirement for `restricted` and `knock_restricted`, `Other (<rule>)` for any other rule, and `Unknown` while the join rules are not known.

#### Scenario: Invite only room
- **WHEN** a joined room's join rule is `invite`
- **THEN** the line reads `Access: Invite only [J] change`

#### Scenario: Unknown join rules
- **WHEN** a joined room's join rules are not known
- **THEN** the line reads `Access: Unknown [J] change`

### Requirement: Access line for space members
The `Access:` line SHALL read `Members of <spaces>` for `restricted` and `Members of <spaces>, or ask to join` for `knock_restricted`, or `Space members` and `Space members, or ask to join` when they allow no space. `<spaces>` lists the allowed spaces separated by `, `, each by its display name when joined and by its room id otherwise.

#### Scenario: Restricted room
- **WHEN** a joined room's join rule is `restricted`, allowing the joined space `Team` and the unknown `!x:s`
- **THEN** the line reads `Access: Members of Team, !x:s [J] change`

### Requirement: Join rule key
`J` SHALL change who can join the room, following `room-moderation` Change the join rule. It SHALL work from any line of the buffer.

#### Scenario: Change the join rule from the info buffer
- **WHEN** the user presses `J` on the `Room ID:` line of the room info buffer of a joined room they may change
- **THEN** `Who can join <room>: ` is read with `completing-read`

#### Scenario: Join rule on an invite
- **WHEN** the user presses `J` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

### Requirement: Join rules fetched on open
Opening the room info of a joined room whose join rules are unknown SHALL fetch them (see `room-moderation` Join rules fetch) and re-render the buffer when they arrive. Known join rules SHALL NOT be fetched.

#### Scenario: Unknown join rules on open
- **WHEN** the user opens the room info of a joined room with unknown join rules and the fetch answers `{"join_rule":"public"}`
- **THEN** the buffer re-renders with `Access: Public (anyone can join) [J] change`

#### Scenario: Known join rules on open
- **WHEN** the user opens the room info of a joined room whose join rule is `invite`
- **THEN** no join rules request is sent

### Requirement: History line
The `History:` line SHALL show the label of the room's history visibility (see `room-moderation` History visibility choices), or `Unknown` while the value is not known, followed by the `[H] change` hint in the comment face.

#### Scenario: History line
- **WHEN** a joined room's history visibility is `joined`
- **THEN** the line after the `Access:` line reads `History: Members, since they joined [H] change`

#### Scenario: History not known yet
- **WHEN** a joined room's history visibility is unknown
- **THEN** the line after the `Access:` line reads `History: Unknown [H] change`

#### Scenario: No history line for an invite
- **WHEN** the room is an invite
- **THEN** no `History:` line is shown

### Requirement: Room info fetches an unknown history visibility
Opening the room info buffer of a joined room whose history visibility is unknown SHALL fetch `GET /rooms/<r>/state/m.room.history_visibility/` and re-render when it arrives. A `404` SHALL record `shared`. Other errors SHALL leave it unknown, with no error shown. A value a sync set while the request was in flight SHALL NOT be replaced. A known value SHALL NOT be fetched.

#### Scenario: Restored room without a cached value
- **WHEN** the room info of `!r:s`, whose history visibility is unknown, is opened and the fetch returns `{"history_visibility": "world_readable"}`
- **THEN** the buffer re-renders with `History: Anyone, even without joining [H] change`

#### Scenario: No event on the server
- **WHEN** the fetch answers `404`
- **THEN** the buffer shows `History: Members, all history [H] change`

#### Scenario: Known value
- **WHEN** the room info of a room whose history visibility is `shared` is opened
- **THEN** no history visibility request is sent

### Requirement: Fetched history visibility shown in room info
Any fetch of the history visibility that records a value, including the one set history visibility makes before its prompt, SHALL re-render the room's open room info buffer, even when the prompt is then cancelled.

#### Scenario: Prompt cancelled after the fetch
- **WHEN** the room info buffer of `!r:s` shows `History: Unknown [H] change`, the user presses `H`, the fetch returns `{"history_visibility": "invited"}` and the user cancels the prompt
- **THEN** the buffer shows `History: Members, since they were invited [H] change`

### Requirement: History visibility key
`H` SHALL change the history visibility, following `room-moderation`. It SHALL work from any line of the buffer.

#### Scenario: Change from a member line
- **WHEN** the user presses `H` on a member line of the room info buffer of a joined room they may change
- **THEN** the history visibility prompt opens

### Requirement: Addresses in the Links section
For a joined room, after `Room ID:`, the Links section SHALL show `Main address: <alias>` (`None`, or `Unknown` while unknown), `Alternative addresses:` followed by `  - <alias>` lines (omitted when there are none), `Local addresses: [A] add` followed by `  - <alias>` lines (`Local addresses: Unknown [A] add` while unknown), `Room directory: Published|Not published|Unknown [V] toggle`, and a hint line. Hints SHALL use the comment face.

#### Scenario: Room with addresses
- **WHEN** `Dev` has main address `#dev:s`, alternative `#d:s`, local addresses `#d:s` and `#dev:s`, and is in the directory
- **THEN** the Links section reads `Room ID: !r:s`, `Main address: #dev:s`, `Alternative addresses:`, `  - #d:s`, `Local addresses: [A] add`, `  - #d:s`, `  - #dev:s`, `Room directory: Published [V] toggle`, then the hint line

#### Scenario: Room without addresses
- **WHEN** a joined room has no published address, no local address and is not in the directory
- **THEN** the section shows `Main address: None`, `Local addresses: [A] add` and `Room directory: Not published [V] toggle`, without `Alternative addresses:`

### Requirement: Address hint line
The Links section of a joined room SHALL end with `[RET] address actions [m] main [p] alternatives [D] remove`, in the comment face.

#### Scenario: Hint shown
- **WHEN** the room info of a joined room is shown
- **THEN** the line after `Room directory:` reads `[RET] address actions [m] main [p] alternatives [D] remove`

### Requirement: Address lines carry their address
The `Main address:` line, when it shows an address, and every address line of the alternatives and local lists SHALL carry that address, so that address commands act on the line at point. Re-rendering SHALL keep point on the line of the same address, in the same list when the address is still listed there, even when lines were added or removed above it.

#### Scenario: Main address line
- **WHEN** point is on `Main address: #dev:s` and the user presses `D`
- **THEN** the removal acts on `#dev:s`

#### Scenario: Point kept on an address after re-rendering
- **WHEN** point is on the local address `#dev:s`, also the main address, and the buffer re-renders after alternative addresses were published
- **THEN** point is on the local address line `#dev:s`

### Requirement: Addresses fetched on open
Opening the room info of a joined room SHALL fetch its local addresses and directory visibility, and its published addresses when unknown (see `room-moderation`), re-rendering the buffer when each arrives.

#### Scenario: Directory visibility on open
- **WHEN** the user opens the room info of `Dev` and the directory fetch answers `{"visibility":"private"}`
- **THEN** the buffer re-renders with `Room directory: Not published [V] toggle`

#### Scenario: Known published addresses
- **WHEN** the user opens the room info of a joined room whose published addresses are known
- **THEN** no `m.room.canonical_alias` request is sent

### Requirement: Address keys
`A` SHALL add a local address, `m` set the main address, `p` set the alternative addresses and `V` toggle the room directory, following `room-moderation`, from any line. `D` on an address line SHALL remove that address when it is a local address, and otherwise ask `Unpublish the address <alias>? ` and unpublish it on yes.

#### Scenario: Add from the info buffer
- **WHEN** the user presses `A` in the room info of a joined room
- **THEN** `New address: #` is read

#### Scenario: Unpublish another server's address
- **WHEN** the user presses `D` on the line of `#dev:other`, published but not a local address, and answers yes
- **THEN** `Unpublish the address #dev:other? ` is asked and it is unpublished, after the permission check

### Requirement: Address removal with unknown local addresses
When the local addresses are unknown, `D` on an address line SHALL fetch them first and then decide between removing and unpublishing. When that fetch fails, `Failed to fetch the addresses of <room>: <error>` SHALL be shown and nothing done.

#### Scenario: Unknown local addresses
- **WHEN** the user presses `D` on the line of `#x:s` while the room's local addresses are unknown, and the fetch lists `#x:s`
- **THEN** `Remove the address #x:s? ` is asked, not the unpublish question

### Requirement: Address actions with RET
`RET` on an address line SHALL read an action with `completing-read` (`Action for <alias>: `) among those that apply: `Make main address` (not the main address), `Publish as alternative` (not published), `Unpublish` (published), `Remove address` (local), and `Copy address`, and run it on that address.

#### Scenario: Local address not published
- **WHEN** the user presses `RET` on the local address `#x:s`, which is not published, in a room with a main address
- **THEN** the actions are `Make main address`, `Publish as alternative`, `Remove address` and `Copy address`

#### Scenario: Copy the address
- **WHEN** the user picks `Copy address` on `#x:s`
- **THEN** `#x:s` is added to the kill ring and `Copied #x:s` is shown

### Requirement: Guests line
The `Guests:` line SHALL show the label of the room's guest access (see `room-moderation` Guest access choices), or `Unknown` while the value is not known, followed by the `[G] change` hint in the comment face.

#### Scenario: Guests allowed
- **WHEN** a joined room's guest access is `can_join`
- **THEN** the line after the `History:` line reads `Guests: Allowed [G] change`

#### Scenario: Guest access not known yet
- **WHEN** a joined room's guest access is unknown
- **THEN** the line after the `History:` line reads `Guests: Unknown [G] change`

#### Scenario: No guests line for an invite
- **WHEN** the room is an invite
- **THEN** no `Guests:` line is shown

### Requirement: Room info fetches an unknown guest access
Opening the room info buffer of a joined room whose guest access is unknown SHALL fetch `GET /rooms/<r>/state/m.room.guest_access/` and re-render when it arrives. A `404` SHALL record `forbidden`. Other errors SHALL leave it unknown, with no error shown. A value a sync set while the request was in flight SHALL NOT be replaced. A known value SHALL NOT be fetched.

#### Scenario: Restored room without a cached guest access
- **WHEN** the room info of `!r:s`, whose guest access is unknown, is opened and the fetch returns `{"guest_access": "can_join"}`
- **THEN** the buffer re-renders with `Guests: Allowed [G] change`

#### Scenario: No guest access event on the server
- **WHEN** the fetch answers `404`
- **THEN** the buffer shows `Guests: Forbidden [G] change`

#### Scenario: Known guest access
- **WHEN** the room info of a room whose guest access is `forbidden` is opened
- **THEN** no guest access request is sent

### Requirement: Fetched guest access shown in room info
Any fetch of the guest access that records a value, including the one set guest access makes before its prompt, SHALL re-render the room's open room info buffer, even when the prompt is then cancelled.

#### Scenario: Guest access prompt cancelled after the fetch
- **WHEN** the room info buffer of `!r:s` shows `Guests: Unknown [G] change`, the user presses `G`, the fetch returns `{"guest_access": "can_join"}` and the user cancels the prompt
- **THEN** the buffer shows `Guests: Allowed [G] change`

### Requirement: Guest access key
`G` SHALL change the guest access, following `room-moderation` Change the guest access. It SHALL work from any line of the buffer.

#### Scenario: Change the guest access from a member line
- **WHEN** the user presses `G` on a member line of the room info buffer of a joined room they may change
- **THEN** the guest access prompt opens

### Requirement: Status bubble edges match the line
In GUI frames that can display SVG images, the left cap, content background and right cap of every active Status bubble (Favorite, Low Priority, Direct Message) SHALL cover the same rows, from the top to the bottom of the bubble's line, measured in the window that shows the room info buffer. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The buffer text SHALL stay unchanged.

#### Scenario: Favourite room in a GUI frame
- **WHEN** a favourite room's info buffer is shown in a GUI frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of the Favorite bubble have the same top and bottom as its content background, and the line text, the edge characters, the icon, `Favorite` and the `[a] toggle` hint, is the same as before

#### Scenario: Low priority and direct message
- **WHEN** the room is low priority, or a direct message, and its info buffer is shown in such a frame
- **THEN** the caps of the Low Priority, or Direct Message, bubble also span its line

#### Scenario: Status toggled on
- **WHEN** the user presses `a`, `l` or `d` and the status becomes active
- **THEN** the newly active bubble's caps span its line after the re-render

#### Scenario: Rendered before it was shown
- **WHEN** the room info buffer was rendered while no window showed it, and a window in a GUI frame with SVG support then shows it
- **THEN** the buffer is rendered again once, and the active bubbles' caps span their lines in that window

#### Scenario: Text scale change
- **WHEN** the user presses `C-x C-+` or `C-x C--` in a room info buffer shown in a GUI frame
- **THEN** the buffer is re-rendered once, the caps take the new line height, and point stays on the same line

#### Scenario: Terminal or no SVG
- **WHEN** the room info buffer is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the active bubbles use the edge characters as glyphs, as before, with no `display` property on them

#### Scenario: Inactive status unchanged
- **WHEN** a status is not active
- **THEN** its line is drawn in the comment face without bubble edges, as before

### Requirement: Permissions section
The room info buffer of a joined room SHALL show, between the Links section and the members header, `── Permissions ──`, a hint line `[RET] change [S] change a permission [!] toggle read-only`, the own level line, then one line `<permission>: <level label>` per permission, in the order of the room permissions list. With unknown power levels the section SHALL show `Permissions unknown` instead of these lines.

#### Scenario: Default power levels
- **WHEN** a joined room has power levels `{users_default: 0, events_default: 0}`
- **THEN** the section lists `Send messages: Default (0)`, `Kick users: Moderator (50)` and `Notify everyone (@room): Moderator (50)`

#### Scenario: Read-only room
- **WHEN** the room's power levels have `events_default` 50 and no `m.room.message` entry
- **THEN** the section lists `Send messages: Moderator (50)`

#### Scenario: Unknown power levels
- **WHEN** the room's power levels are unknown
- **THEN** the section shows `Permissions unknown`, and no `Your level:` line

#### Scenario: Permissions of an invite
- **WHEN** the room is an invite
- **THEN** no Permissions section is shown

### Requirement: Own level line
The own level line SHALL read `Your level: <label>`, where the label is the user's own power level in the room in the format of the permission lines, or `Creator` for a creator of the room (room version 12 or later). It SHALL NOT be a permission line: `RET` and `S` on it SHALL act as off a permission line. It SHALL follow changes of the power levels and of the creators.

#### Scenario: Moderator
- **WHEN** the user has level 50 in the joined room `Dev`
- **THEN** the line right under the Permissions hint line reads `Your level: Moderator (50)`

#### Scenario: Default level
- **WHEN** the room's power levels are `{users_default: 0}` and do not list the user
- **THEN** the line reads `Your level: Default (0)`

#### Scenario: Custom level
- **WHEN** the user has level 75 and `users_default` is 0
- **THEN** the line reads `Your level: Custom (75)`

#### Scenario: Creator
- **WHEN** the user is a recorded creator of a room of version 12
- **THEN** the line reads `Your level: Creator`

#### Scenario: S on the own level line
- **WHEN** the user presses `S` on the `Your level:` line
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: RET on the own level line
- **WHEN** the user presses `RET` on the `Your level:` line
- **THEN** no permission level prompt opens and `No member on this line` is shown

#### Scenario: Level changed
- **WHEN** the room info buffer is open and the user's level changes from 0 to 50
- **THEN** after the re-render the line reads `Your level: Moderator (50)`

### Requirement: Permission lines
Each permission line SHALL carry its permission, so that commands act on the permission at point. After a re-render, point SHALL stay on the line of the same permission.

#### Scenario: RET on a permission line
- **WHEN** the user presses `RET` on the `Ban users` line
- **THEN** the level prompt for `Ban users` opens

#### Scenario: Re-render keeps the permission line
- **WHEN** point is on the `Invite users` line and the buffer re-renders after a change
- **THEN** point is on the `Invite users` line

### Requirement: Permission keys
In the room info buffer, `S` SHALL change a permission from any line: on a permission line it changes that one, elsewhere it reads the permission with `completing-read`. `!` SHALL toggle read-only from any line.

#### Scenario: S off a permission line
- **WHEN** the user presses `S` on the `Room ID:` line
- **THEN** `Change permission: ` is read with `completing-read`

#### Scenario: Toggle read-only
- **WHEN** the user presses `!` in the room info buffer of a room where regular members can send messages, and may change it
- **THEN** the room is made read-only

### Requirement: Room info fetches unknown power levels
Opening the room info buffer of a joined room whose power levels are unknown SHALL fetch `GET /rooms/<r>/state/m.room.power_levels/`; a `404` SHALL record empty power levels whose `state_default` is 0. Once recorded, the buffer SHALL re-render. A failed fetch SHALL leave them unknown, silently.

#### Scenario: Fetched on open
- **WHEN** the user opens the room info of a joined room whose power levels are unknown, and the server returns `{"kick": 75}`
- **THEN** the buffer re-renders with `Kick users: Custom (75)`

#### Scenario: Known power levels
- **WHEN** the room's power levels are known
- **THEN** opening the room info sends no power-levels request

### Requirement: My name line
The `My name here:` line of a joined room SHALL show the user's display name in that room (room name, else global name, else the user id), followed by ` (profile: <global name>)` in the comment face when a room name is set, a global name is known, and they differ, then the hint ` [n] change [M] avatar` in the comment face. It SHALL re-render when the user's name in the room or the global name changes.

#### Scenario: Same name as the profile
- **WHEN** the user's name in `Dev` and the global name are both `Me`
- **THEN** the line reads `My name here: Me [n] change [M] avatar`

#### Scenario: Room nickname
- **WHEN** the user's name in `Dev` is `Captain` and the global name is `Me`
- **THEN** the line reads `My name here: Captain (profile: Me) [n] change [M] avatar`

#### Scenario: Global name unknown
- **WHEN** the user's name in `Dev` is `Captain` and no global name is known yet
- **THEN** the line reads `My name here: Captain [n] change [M] avatar`, and the profile suffix appears once the global name is fetched

### Requirement: Room profile keys
In the room info buffer of a joined room, `n` SHALL run the room display name command and `M` the room avatar command for that room (`C-u M` resets the avatar to the profile avatar), from any line of the buffer, following `user-profile`. In the room info buffer of an invite they SHALL show `Only available in joined rooms`.

#### Scenario: Set my name from the info buffer
- **WHEN** the user presses `n` on a member line of the room info buffer of `Dev`
- **THEN** `Display name in Dev: ` is read

#### Scenario: Reset my avatar from the info buffer
- **WHEN** the user presses `C-u M` in the room info buffer of `Dev`
- **THEN** `Use your profile avatar in Dev? ` is asked and no file is read

#### Scenario: Invite
- **WHEN** the user presses `M` in the room info buffer of a room they are invited to
- **THEN** `Only available in joined rooms` is shown

### Requirement: Room version line
The `Room version:` line of a joined room SHALL show the room's version, followed by ` (unstable)` when the server's capabilities list that version as `unstable`, then, when the upgrade is offered, the hint of the Upgrade hint requirement. The version SHALL read `Unknown` while it is not known. Without known capabilities, or when they do not list the version, no mark is shown.

#### Scenario: Stable version
- **GIVEN** the joined room has version `10`, the capabilities list `10` as `stable`, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line right after `Room Type: Room` reads `Room version: 10 [^] upgrade`

#### Scenario: Unstable version
- **GIVEN** the joined room has version `1`, the capabilities list `1` as `unstable`, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 1 (unstable) [^] upgrade`

#### Scenario: Capabilities not known
- **GIVEN** the joined room has version `1`, the capabilities have not been read, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 1 [^] upgrade`

#### Scenario: Unknown version
- **GIVEN** the joined room's version is not known and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: Unknown [^] upgrade`

#### Scenario: Version of an invite
- **WHEN** the room is an invite
- **THEN** no `Room version:` line is shown

### Requirement: Upgrade hint
The `Room version:` line SHALL end with the hint ` [^] upgrade`, in the comment face, only when the upgrade is offered: the room has no tombstone and the user may send the state event `m.room.tombstone` under the send permission rule of `room-permissions` (unknown power levels allow it). Otherwise the line ends after the version and its mark.

#### Scenario: Level too low to upgrade
- **GIVEN** the joined room has version `10`, its power levels have `events` `{"m.room.tombstone": 100}` and the user has level 50
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 10`

#### Scenario: Unstable version without the level to upgrade
- **GIVEN** the joined room has version `1`, the capabilities list `1` as `unstable`, and the user may not send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 1 (unstable)`

#### Scenario: Tombstoned room
- **GIVEN** the joined room has version `10`, is tombstoned, and the user may send `m.room.tombstone`
- **WHEN** the room info buffer renders
- **THEN** the line reads `Room version: 10`

### Requirement: Room version and capabilities fetched on open
Opening the room info of a joined room whose version is unknown SHALL fetch its `m.room.create` state event and re-render once the version is recorded. Opening the room info of a joined room SHALL read the capabilities when they have not been read in this session, and re-render once they arrive. Failures SHALL be silent.

#### Scenario: Unknown version fetched
- **GIVEN** the joined room's version is unknown and the user may send `m.room.tombstone`
- **WHEN** the user opens its room info and the server answers the `m.room.create` request with `{"room_version": "11"}`
- **THEN** the buffer re-renders with `Room version: 11 [^] upgrade`

#### Scenario: Capabilities read once
- **GIVEN** the capabilities were read when another room info buffer opened
- **WHEN** the user opens the room info of a joined room
- **THEN** no capabilities request is sent

### Requirement: Upgrade key
In the room info buffer, `^` SHALL upgrade the room, following `room-upgrades` Upgrade a room, from any line of the buffer. The key is bound whether or not the hint is shown; when the upgrade is not offered, the command refuses with its message (`room-upgrades` Upgrade permission, Room already upgraded).

#### Scenario: Upgrade from the Room ID line
- **WHEN** the user presses `^` on the `Room ID:` line of the room info buffer of a joined room they may upgrade
- **THEN** the capabilities are read and `Upgrade <room> to version: ` is read with `completing-read`

#### Scenario: Upgrade key without the hint
- **GIVEN** the joined room is tombstoned, so its `Room version:` line has no hint
- **WHEN** the user presses `^` in its room info buffer
- **THEN** `This room has already been upgraded` is shown and no request is sent

### Requirement: Ignore key on member lines
On a member, invited or banned line, `h` SHALL ignore that user, or unignore them when already ignored, following `ignored-users`. Off such a line, `h` SHALL read a user to ignore.

#### Scenario: Ignore from the member line
- **WHEN** point is on the line of `@b:s`, who is not ignored, and the user presses `h`
- **THEN** the ignore confirmation names `@b:s`

#### Scenario: Unignore from the member line
- **WHEN** point is on the line of `@b:s`, who is ignored, and the user presses `h`
- **THEN** `@b:s` is unignored without a prompt

#### Scenario: Ignore on the own line
- **WHEN** point is on the user's own line and the user presses `h`
- **THEN** `You cannot ignore yourself` is shown and nothing is sent

#### Scenario: Ignore off a member line
- **WHEN** point is on the `Room ID:` line and the user presses `h`
- **THEN** a user to ignore is read with `completing-read`

### Requirement: Encryption line
The `Encryption:` line of a joined room SHALL show `Encrypted`, `Not encrypted`, or `Unknown` while the room's encryption is not known. An invite SHALL have no such line.

#### Scenario: Encrypted room
- **WHEN** the room info of an encrypted room is shown
- **THEN** the line after the `Guests:` line reads `Encryption: Encrypted`

#### Scenario: Invite
- **WHEN** the room is an invite
- **THEN** no `Encryption:` line is shown

### Requirement: Room info fetches an unknown encryption
Opening the room info buffer of a joined room whose encryption is unknown SHALL fetch it and re-render when it is learned. A failed fetch SHALL leave it unknown, with no error shown. An open buffer SHALL also re-render when a later send or link preview learns the encryption. A known value SHALL NOT be fetched.

#### Scenario: Unencrypted room
- **WHEN** the room info of a room of unknown encryption is opened and the fetch answers `404 M_NOT_FOUND`
- **THEN** the line becomes `Encryption: Not encrypted`

#### Scenario: Learned by a later send
- **WHEN** the fetch of the open buffer failed and the check of a later send finds that the room is not encrypted
- **THEN** the line becomes `Encryption: Not encrypted`

#### Scenario: Known encryption
- **WHEN** the room info of an encrypted room is opened
- **THEN** no encryption request is sent
