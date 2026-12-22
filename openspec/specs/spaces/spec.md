# spaces Specification

## Purpose

Lets the user browse a Matrix space's full hierarchy, including rooms they have not joined, and open or join rooms and sub-spaces from it.

## Requirements

### Requirement: Space buffer
Opening a space SHALL show the buffer `*neoment-space: <name>*`, without the space ID, with initial content `Loading space...`. It SHALL then fetch `GET /_matrix/client/v1/rooms/<space>/hierarchy`. On failure of a current load (see "Stale hierarchy loads") it shows `Failed to fetch space hierarchy: <e>`.

#### Scenario: Hierarchy fails
- **WHEN** the hierarchy request of a current load returns 403
- **THEN** `Failed to fetch space hierarchy: <e>` is shown

#### Scenario: Space buffer name
- **WHEN** the user opens space `!sp:s`, named `Neovim Brasil`
- **THEN** the buffer is named `*neoment-space: Neovim Brasil*`

### Requirement: Hierarchy pagination
Every load of the space buffer SHALL fetch all pages of the hierarchy. While a response has `next_batch`, the next page SHALL be requested with the query `from=<next_batch>`. The `rooms` of all pages, in page order, SHALL be rendered once, after the last page; until then the buffer keeps its content. The last page is defined by "Hierarchy paging end". A failure on any page shows `Failed to fetch space hierarchy: <e>` and leaves the buffer unchanged.

#### Scenario: Two pages
- **WHEN** the first hierarchy response lists `!sp:s` and `!geral:s` with `next_batch` `t1`, and the request with `from=t1` lists `!dev:s` without `next_batch`
- **THEN** exactly two hierarchy requests are sent, the second with `from=t1`, and the tree shows both `geral` and `dev`

#### Scenario: Nothing rendered before the last page
- **WHEN** the first page has `next_batch` and the second page has not arrived
- **THEN** the buffer still shows `Loading space...`

#### Scenario: Rooms of a later page are actionable
- **WHEN** `!dev:s` arrived only on the second page and the user moves point to its line and presses `d`
- **THEN** the remove action targets `!dev:s`

#### Scenario: Later page fails
- **WHEN** a reload's first page has `next_batch` and the request with `from` returns 500
- **THEN** `Failed to fetch space hierarchy: <e>` is shown and the buffer keeps the previous tree

#### Scenario: Single page
- **WHEN** the first response has no `next_batch`
- **THEN** exactly one hierarchy request is sent, without `from`, and the tree is rendered

### Requirement: Hierarchy paging end
A page SHALL be the last page of a load when its `next_batch` is absent, empty, or equal to a `from` already sent in the same load, or when it lists no `rooms`.

#### Scenario: Repeated token
- **WHEN** the request with `from=t1` answers with `next_batch` `t1` again
- **THEN** no further hierarchy request is sent and the accumulated rooms are rendered

#### Scenario: Token cycle
- **WHEN** the request with `from=t1` answers with `next_batch` `t2`, and the request with `from=t2` answers with `next_batch` `t1`
- **THEN** no second request with `from=t1` is sent and the rooms of the three pages are rendered

#### Scenario: Empty next_batch
- **WHEN** the first response has `next_batch` `""`
- **THEN** exactly one hierarchy request is sent and the tree is rendered

#### Scenario: Page without rooms
- **WHEN** the request with `from=t1` answers with no `rooms` and `next_batch` `t2`
- **THEN** no request with `from=t2` is sent and the rooms received so far are rendered

### Requirement: Stale hierarchy loads
A hierarchy load SHALL stop, sending no further page request, rendering nothing and showing no message, when its buffer was killed or a newer load of the same buffer started after it.

#### Scenario: Buffer killed while paging
- **WHEN** the first page has `next_batch` and the buffer is killed before it arrives
- **THEN** no request with `from` is sent and no message is shown

#### Scenario: Buffer killed between pages
- **WHEN** the first page arrived, the buffer is killed, and the second page then arrives with `next_batch`
- **THEN** no error occurs and no further request is sent

#### Scenario: Newer reload started while paging
- **WHEN** a load is waiting for its second page and the user presses `g`, and the older load's page arrives after the newer load started
- **THEN** the older load sends no further request and does not render, and only the newer load renders the tree

#### Scenario: Superseded load fails
- **WHEN** a load waiting for its second page is superseded by a newer load and its page request then returns 500
- **THEN** no `Failed to fetch space hierarchy: <e>` is shown and no further request is sent

#### Scenario: Action reload while paging
- **WHEN** a load is waiting for its second page and toggling a suggested room succeeds, starting a newer load, and the older load's second page then arrives
- **THEN** the older page is dropped: nothing is rendered and no further request is sent

#### Scenario: Older single-page response arrives late
- **WHEN** two reloads are in flight and the older one's response arrives after the newer one rendered
- **THEN** the buffer keeps the newer tree

### Requirement: Space layout
The buffer SHALL show, in order: the space name (title face), the space avatar line when one is shown (see Space avatar), an empty line, `Topic:` (bold), then the non-empty topic lines or `No topic`, an empty line, `Rooms:` (bold), then the tree. Each tree line is `<indent><icon>  <name> (<n> members)`, followed by ` - <first topic line...>` in the comment face when there is a topic. The root space comes first. Joined rooms carry an inline `Joined` bubble.

#### Scenario: Unnamed child
- **WHEN** a child has an empty name and is unknown locally
- **THEN** it is shown as `(No Name)`

#### Scenario: Empty space
- **WHEN** the hierarchy has no children
- **THEN** `  No rooms in this space` is shown

### Requirement: Space avatar
In a graphical frame, the space buffer SHALL show the space's avatar on its own line right after the space name, 16×8 by default. The avatar is the first `mxc://` URL among the hierarchy root entry's `avatar_url` and the space's locally known avatar, in that order; only that avatar is downloaded. With no such avatar, in a terminal frame, or when the download fails, no avatar line or placeholder is shown. The buffer SHALL never show more than one avatar.

#### Scenario: Avatar from the hierarchy
- **WHEN** the space buffer of `!sp:s` is shown in a graphical frame and the hierarchy root entry has `avatar_url` `mxc://s/av`
- **THEN** `mxc://s/av` is downloaded and its image appears on the line after the space name, before the empty line that precedes `Topic:`

#### Scenario: Fallback to the local avatar
- **WHEN** the hierarchy root entry has no `avatar_url` and the locally known space room has avatar `mxc://s/local`
- **THEN** the image of `mxc://s/local` is shown

#### Scenario: Non-mxc root avatar with a local avatar
- **WHEN** the hierarchy root entry has `avatar_url` `https://evil/x.png` and the locally known space room has avatar `mxc://s/local`
- **THEN** the image of `mxc://s/local` is shown and `https://evil/x.png` is not downloaded

#### Scenario: No avatar
- **WHEN** neither the hierarchy root entry nor the local space room has an avatar
- **THEN** the buffer shows the space name followed directly by the empty line and `Topic:`

#### Scenario: Non-homeserver avatar
- **WHEN** the root avatar URL is `https://evil/x.png` and the space has no local `mxc://` avatar
- **THEN** nothing is downloaded and no avatar line is shown

#### Scenario: Terminal frame
- **WHEN** the space buffer is shown in a terminal frame
- **THEN** no avatar is downloaded and no avatar line is shown

#### Scenario: Download fails
- **WHEN** downloading the avatar returns an error
- **THEN** no avatar line is shown and the rest of the buffer is unchanged

#### Scenario: Reload
- **WHEN** the user presses `g` in a space buffer that shows an avatar
- **THEN** after the reload the buffer shows exactly one avatar, and point stays on its item; point on the title line stays on the title, and point anywhere on the avatar line does not move to the title

### Requirement: Space avatar fetched when shown
The space avatar SHALL be downloaded only while the space buffer is shown in a window of a graphical frame, on any frame. When the hierarchy is rendered while the buffer is not shown in such a window, the avatar SHALL be fetched and shown as soon as the buffer is shown in one. This follows the rules of Space avatar, including that the buffer never shows more than one avatar.

#### Scenario: Buffer hidden while the hierarchy loads
- **WHEN** the space has avatar `mxc://s/av`, the user switches to another buffer before the hierarchy finishes loading, and later shows the space buffer again in a graphical frame
- **THEN** nothing is downloaded while the buffer is hidden, and once it is shown `mxc://s/av` is downloaded and exactly one avatar appears on the line after the space name

#### Scenario: Shown again with the avatar already present
- **WHEN** a space buffer that already shows its avatar is hidden and shown again
- **THEN** the buffer still shows exactly one avatar

#### Scenario: Shown again in a terminal frame
- **WHEN** the hierarchy was rendered while the space buffer was hidden and the buffer is then shown only in a terminal frame
- **THEN** no avatar is downloaded and no avatar line is shown

### Requirement: Space avatar actions
In the space buffer, `o` SHALL open the space avatar with the attachment handler (origin `avatar`, see `media-attachments` Open mxc image, named after the space name), or show `No avatar image to open` when the space has no `mxc://` avatar. `z` SHALL toggle the shown avatar between 16×8 and the window size in place, without moving point, or show `No avatar image to zoom` when no avatar is shown. The zoom state survives a reload; a failed resize changes nothing (see scenario).

#### Scenario: Open avatar
- **WHEN** the space avatar is `mxc://s/av` and the user presses `o`
- **THEN** `mxc://s/av` is downloaded and passed to the attachment handler with origin `avatar`

#### Scenario: Open a WebP avatar
- **WHEN** the space `Neovim Brasil` has an avatar that is a WebP image and the user presses `o`
- **THEN** the attachment handler gets a file ending in `.webp`, with `:filename` `Neovim_Brasil.webp` and `:mimetype` `image/webp`

#### Scenario: No avatar to open
- **WHEN** the space has no `mxc://` avatar and the user presses `o`
- **THEN** `No avatar image to open` is shown

#### Scenario: Zoom avatar
- **WHEN** an avatar is shown and the user presses `z`
- **THEN** the avatar is resized to fit the window, and pressing `z` again restores the 16×8 size, with exactly one avatar shown each time

#### Scenario: Zoom image cannot be made
- **WHEN** an avatar is shown, its cached file can no longer be made into an image, and the user presses `z`
- **THEN** the avatar stays as it was, the zoom state does not change, and `Cannot zoom the avatar image` is shown

#### Scenario: No avatar to zoom
- **WHEN** no avatar is shown (for example, in a terminal frame) and the user presses `z`
- **THEN** `No avatar image to zoom` is shown

### Requirement: Hierarchy order
Children SHALL follow the `children_state` of each space, recursively, with each room or space listed once.

#### Scenario: Room in two sub-spaces
- **WHEN** a room is a child of two sub-spaces
- **THEN** it appears only once

### Requirement: Space actions
RET on an item the user has not joined SHALL ask `Do you want to join this room?` (Join/Cancel). Join uses the `via` servers from `m.space.child` and then opens the room. RET on a joined space opens the space buffer, and on a joined room opens the room. RET on a non-item line shows `No room or space under the cursor`. In the space buffer, `q` kills that buffer, `g` reloads, and `f`, `F`, `l` work as in the room buffer. Outside a space buffer, see "Space commands outside a space buffer".

#### Scenario: Join from space
- **WHEN** the user confirms Join on an unjoined room
- **THEN** a join request with the child's `via` servers is sent, and the room opens on success

### Requirement: Space commands outside a space buffer
The space buffer commands (reload, add a room, create a room, remove a room, toggle suggested, create a subspace, quit) SHALL stay available by name (`M-x`). Run outside a space buffer, each SHALL signal the user error `Not in a space buffer`, send no request and change no buffer. A yanked space buffer line SHALL NOT count as a space buffer. Inside a space buffer they behave as before.

#### Scenario: Reload outside a space buffer
- **WHEN** the user runs `M-x neoment-space-reload` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no hierarchy request is sent

#### Scenario: Add room outside a space buffer
- **WHEN** the user runs `M-x neoment-space-add-room` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no room picker is shown and no state event is sent

#### Scenario: Create room outside a space buffer
- **WHEN** the user runs `M-x neoment-space-create-room` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no prompt is shown and no request is sent

#### Scenario: Create subspace outside a space buffer
- **WHEN** the user runs `M-x neoment-space-create-subspace` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no prompt is shown and no request is sent

#### Scenario: Quit outside a space buffer
- **WHEN** the user runs `M-x neoment-space-quit` in a buffer that is not a space buffer
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** the current buffer is not killed

#### Scenario: Remove room on a yanked space line
- **GIVEN** a line of the space buffer, with its room item, yanked into a buffer that is not a space buffer
- **WHEN** the user runs `M-x neoment-space-remove-room` on that line
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no confirmation is asked and no state event is sent

#### Scenario: Toggle suggested on a yanked space line
- **GIVEN** a line of the space buffer, with its room item, yanked into a buffer that is not a space buffer
- **WHEN** the user runs `M-x neoment-space-toggle-suggested` on that line
- **THEN** the user error `Not in a space buffer` is signalled
- **AND** no state event is sent

#### Scenario: Reload inside a space buffer
- **WHEN** the user presses `g` or runs `M-x neoment-space-reload` in the buffer of space `!sp:s`
- **THEN** `GET /_matrix/client/v1/rooms/!sp:s/hierarchy` is sent, as before

### Requirement: Space management permission
The user SHALL be allowed to manage the children of a space exactly when: the space's power levels are unknown, the user is a creator, or the user's level is at least the level for `m.space.child`. The user's level is `users[<user>]`, else `users_default`, else 0. The required level is `events["m.space.child"]`, else `state_default`. A missing `state_default` counts as 50, or as 0 when the space has no power-levels event at all.

#### Scenario: Default moderator requirement
- **WHEN** the space's power levels are `{users: {"@me:s": 0}}` and the user is `@me:s`
- **THEN** the user may not manage the space's children

#### Scenario: Explicit level for space children
- **WHEN** the space's power levels are `{state_default: 50, events: {"m.space.child": 0}}` and the user has no entry in `users`
- **THEN** the user may manage the space's children

#### Scenario: Admin
- **WHEN** the space's power levels are `{users: {"@me:s": 100}}` and the user is `@me:s`
- **THEN** the user may manage the space's children

#### Scenario: Unknown power levels
- **WHEN** the space's power levels are unknown
- **THEN** the user may manage the space's children, and the server decides

#### Scenario: No power-levels event
- **WHEN** fetching the space's power levels returned `404`
- **THEN** every member may manage the space's children

#### Scenario: Version 12 creator
- **WHEN** the user is a creator of a version 12 space whose power levels do not list them
- **THEN** the user may manage the space's children

### Requirement: Space power levels on open
Opening or reloading a space buffer SHALL fetch the space's power levels and creators when the space is a joined room and they are unknown, as opening a room does. Fetching SHALL be silent, and known values SHALL NOT be fetched again.

#### Scenario: Unknown power levels fetched
- **WHEN** the user opens the space buffer of joined space `!sp:s` whose power levels are unknown
- **THEN** `GET /rooms/!sp:s/state/m.room.power_levels/` is sent

#### Scenario: Known power levels not fetched
- **WHEN** the user opens the space buffer of `!sp:s` whose power levels are known
- **THEN** no power-levels request is sent

### Requirement: Add a room to a space
`a` in the space buffer SHALL let the user pick a room from the add candidates with the prompt `Add room to space:`. For the picked room, the client SHALL send `PUT /rooms/<space>/state/m.space.child/<room>` with content `{"via": [<user's server>]}`. On success it shows `Added <room> to <space>` and reloads the buffer. On failure it shows `Error adding room to space: <e>`.

#### Scenario: Room added
- **WHEN** the user presses `a` in the space buffer of `!sp:s`, on server `s`, and picks `!r:s` named `dev`
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!r:s` with `{"via":["s"]}` is sent, and on success `Added dev to Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Server refuses
- **WHEN** the add request returns `403`
- **THEN** `Error adding room to space: <e>` is shown and the buffer is not reloaded

#### Scenario: No permission
- **WHEN** the user presses `a` and may not manage the children of the buffer's space
- **THEN** `You do not have permission to manage rooms in this space` is shown, and no picker opens and no request is sent

### Requirement: Add candidates
The add candidates SHALL be the user's joined rooms and spaces (direct messages included), excluding the buffer's space, every known space whose subtree contains it (to prevent cycles), and its direct children in the hierarchy root's `children_state`. Children known only locally are still candidates. With no candidates, `a` SHALL show `No rooms to add to this space` and open no picker.

#### Scenario: Existing child excluded
- **WHEN** the hierarchy root `!sp:s` lists `!geral:s` in `children_state` and the user is a member of `!geral:s` and `!r:s`
- **THEN** the candidates contain `!r:s` and not `!geral:s` or `!sp:s`

#### Scenario: Ancestor spaces excluded
- **WHEN** `!sp:s` is a child of `!mid:s`, which is a child of `!top:s`, and the user is a member of both
- **THEN** neither `!mid:s` nor `!top:s` is a candidate

#### Scenario: Existing cycle ends
- **WHEN** the local `space_rooms` already hold a cycle of spaces above `!sp:s`
- **THEN** the candidates are computed, each space being visited once, and the spaces of the cycle are not candidates

#### Scenario: Stale local child offered
- **WHEN** the local `space_rooms` of `!sp:s` lists `!stale:s`, which the hierarchy root's `children_state` does not
- **THEN** `!stale:s` is a candidate

#### Scenario: Joined sub-space offered
- **WHEN** the user is a member of space `!other:s`, which is not a child of `!sp:s`
- **THEN** `!other:s` is a candidate

#### Scenario: Direct message offered
- **WHEN** the user is a member of direct-message room `!dm:s`, which is not a child of `!sp:s`
- **THEN** `!dm:s` is a candidate

#### Scenario: No candidates
- **WHEN** every room the user is a member of is `!sp:s` itself or already a child of it
- **THEN** `No rooms to add to this space` is shown and no picker opens

### Requirement: Remove a room from a space
`d` on a tree line other than the root SHALL ask `Remove <room> from <parent>?` (Remove/Cancel). `<parent>` is the space whose `children_state` placed the line in the tree. On Remove, the client SHALL send `PUT /rooms/<parent>/state/m.space.child/<room>` with content `{}`. On success it shows `Removed <room> from <parent>` and reloads. On failure it shows `Error removing room from space: <e>`.

#### Scenario: Direct child removed
- **WHEN** the user presses `d` on the line of `!geral:s` (`geral`), a child of `!sp:s` (`Neovim Brasil`), and picks Remove
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!geral:s` with `{}` is sent, and on success `Removed geral from Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Nested child removed from its sub-space
- **WHEN** the user presses `d` on the line of `!x:s`, listed under sub-space `!sub:s`, and picks Remove
- **THEN** the request targets `/rooms/!sub:s/state/m.space.child/!x:s`

#### Scenario: Cancelled
- **WHEN** the user picks Cancel
- **THEN** no request is sent

#### Scenario: Root line
- **WHEN** the user presses `d` on the line of the root space
- **THEN** `The space itself cannot be removed` is shown and no request is sent

#### Scenario: Not on an item
- **WHEN** the user presses `d` on a line that is not a tree item
- **THEN** `No room or space under the cursor` is shown

#### Scenario: No permission in the parent
- **WHEN** the user may not manage the children of the line's parent space
- **THEN** `You do not have permission to manage rooms in this space` is shown before any prompt, and no request is sent

#### Scenario: Server refuses removal
- **WHEN** the removal request returns `403`
- **THEN** `Error removing room from space: <e>` is shown and the buffer is not reloaded

### Requirement: Suggested badge
A tree line whose entry in its parent's `children_state` has `suggested: true` SHALL show an inline `Suggested` bubble after the `Joined` bubble (when present) and before the name. The root line SHALL never show it.

#### Scenario: Suggested child
- **WHEN** `!sp:s` lists `!geral:s` in `children_state` with content `{"via":["s"],"suggested":true}`
- **THEN** the line of `!geral:s` shows the `Suggested` bubble before `geral`

#### Scenario: Not suggested
- **WHEN** the content of `!off:s` in `children_state` has no `suggested`, or `suggested: false`
- **THEN** the line of `!off:s` shows no `Suggested` bubble

### Requirement: Toggle a suggested room
`s` on a tree line other than the root SHALL send `PUT /rooms/<parent>/state/m.space.child/<room>` with the line's `children_state` content, every non-null key kept, `suggested` set to `true` (or `false` when it was `true`), and `via` set to `[<user's server>]` when it has no non-empty `via`. No confirmation is asked. On success it shows `Marked <room> as suggested in <parent>` or `<room> is no longer suggested in <parent>` and reloads. On failure it shows `Error changing suggested room: <e>`.

#### Scenario: Mark as suggested
- **WHEN** the user presses `s` on the line of `!geral:s` (`geral`), whose content in `!sp:s` (`Neovim Brasil`) is `{"via":["s"]}`
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!geral:s` with `{"via":["s"],"suggested":true}` is sent, and on success `Marked geral as suggested in Neovim Brasil` is shown and the hierarchy is fetched again

#### Scenario: Unmark keeps other keys
- **WHEN** the line's content is `{"via":["s"],"order":"a","suggested":true}`
- **THEN** the request body is `{"via":["s"],"order":"a","suggested":false}` and on success `geral is no longer suggested in Neovim Brasil` is shown

#### Scenario: Missing via filled in
- **WHEN** the line's content is `{"order":"b"}` and the user is on server `s`
- **THEN** the request body is `{"order":"b","suggested":true,"via":["s"]}`

#### Scenario: Null keys left out
- **WHEN** the line's content is `{"via":["s"],"order":null}`
- **THEN** the request body is `{"via":["s"],"suggested":true}`

#### Scenario: Root line not suggestible
- **WHEN** the user presses `s` on the line of the root space
- **THEN** `The space itself cannot be suggested` is shown and no request is sent

#### Scenario: Toggle not on an item
- **WHEN** the user presses `s` on a line that is not a tree item
- **THEN** `No room or space under the cursor` is shown

#### Scenario: Toggle without permission
- **WHEN** the user may not manage the children of the line's parent space
- **THEN** `You do not have permission to manage rooms in this space` is shown and no request is sent

#### Scenario: Server refuses toggle
- **WHEN** the toggle request returns `403`
- **THEN** `Error changing suggested room: <e>` is shown and the buffer is not reloaded

### Requirement: Space identity
A joined room SHALL be a space when the `type` of its `m.room.create` content is `m.space`, or when its `space_rooms` is non-empty (for a room whose type is not known, such as one from a cache of an older version). The room type SHALL be saved in and loaded from the cache. The room list sections, icons, pickers and room information SHALL all use this rule, so a space whose last child was removed stays a space.

#### Scenario: Empty space stays a space
- **WHEN** space `!top:s`, whose create event has `type: "m.space"`, loses its last child
- **THEN** it is still listed in the Spaces section with the space icon

#### Scenario: Room type from the create event
- **WHEN** a sync delivers `m.room.create` with content `{"type":"m.space"}` for `!sp:s`
- **THEN** `!sp:s` is a space even with an empty `space_rooms`

#### Scenario: Room type kept in the cache
- **WHEN** a room with type `m.space` is saved to the cache and loaded back
- **THEN** its type is `m.space`

### Requirement: Space cycles in the room list
The room list's space tree SHALL not show a space again below itself. A cycle of spaces, such as one made by another client, SHALL end instead of recursing.

#### Scenario: Two spaces listing each other
- **WHEN** `!top:s` lists `!sub:s` and `!sub:s` lists `!top:s`, both unfolded
- **THEN** the tree of `!top:s` shows `Top` and `Sub` once each

### Requirement: Point across re-renders
When the space buffer is drawn again (a reload with `g`, or the reload after `a`, `d` or `s`), point SHALL move to the start of the tree line that shows the same room under the same parent as the line point was on. If point was not on a tree line, or no line shows that room under that parent, point SHALL go to the same line number as before. An avatar line shown above point is not counted.

#### Scenario: Room added above point
- **WHEN** point is on the line of `!x:s` (`sala-x`) under `!sub:s`, and a reload returns a tree with a new room listed above it
- **THEN** point is on the line of `!x:s` under `!sub:s`, and `d` targets `!x:s`

#### Scenario: Room removed above point
- **WHEN** point is on the line of `!x:s` and a reload returns a tree without `!off:s`, which was listed above it
- **THEN** point is on the line of `!x:s`

#### Scenario: Item at point removed
- **WHEN** the user removes `!geral:s` from `!sp:s` with `d`, and the reloaded tree lists `!geral:s` only under `!sub:s`
- **THEN** point stays on the same line number, which is now the line of `!off:s`, and does not move to `!geral:s` under `!sub:s`

#### Scenario: Last item removed
- **WHEN** the user removes the room on the last tree line and the buffer reloads
- **THEN** point is on the last line of the buffer

#### Scenario: Point on a non-item line
- **WHEN** point is on the title line or on the avatar line and the buffer reloads
- **THEN** point stays on that same line, as it did before this change

#### Scenario: Unchanged tree
- **WHEN** point is on a tree line and the buffer reloads with the same tree, with or without an avatar shown
- **THEN** point is on the same item

### Requirement: Space avatar zoom
`z` in the space buffer SHALL toggle the avatar between 16×8 and the zoomed size, swapping the image in place so point does not move, or show `No avatar image to zoom`. The zoomed avatar SHALL be no wider than the window body and no taller than the window body height minus three lines (at least one line), so the space name and the line after the avatar stay visible with it. The size is taken when `z` is pressed; it does not follow later window resizes.

#### Scenario: Zoomed avatar leaves room for the name and the next line
- **WHEN** the space avatar is shown in a graphical window and the user presses `z`
- **THEN** the avatar's max width is the window body width
- **AND** its max height is the window body height minus three lines of the frame's character height

#### Scenario: Zoom out
- **WHEN** the avatar is zoomed and the user presses `z`
- **THEN** the avatar is shown at 16×8 again and point stays where it was

#### Scenario: No avatar to zoom
- **WHEN** no avatar image is shown and the user presses `z`
- **THEN** `No avatar image to zoom` is shown

### Requirement: Space buffer rename
When a current hierarchy load (see "Stale hierarchy loads") finishes, the space buffer SHALL be renamed to `*neoment-space: <name>*`, where `<name>` is the space name (see "Space name") from that hierarchy. If another buffer already has that name, the space buffer SHALL get a unique name and the other buffer SHALL keep its name. A failed or superseded load SHALL not rename the buffer.

#### Scenario: Unjoined space renamed after the hierarchy
- **WHEN** the user opens space `!abc:s`, which is not known locally, and the hierarchy root entry for `!abc:s` has `name` `Plugins`
- **THEN** after the hierarchy is rendered the buffer is named `*neoment-space: Plugins*`

#### Scenario: Renamed buffer name already taken
- **WHEN** the hierarchy of an unjoined space gives the name `Plugins` and another buffer is already named `*neoment-space: Plugins*`
- **THEN** the other buffer keeps its name and the space buffer gets a unique name based on `*neoment-space: Plugins*`

#### Scenario: Failed load keeps the name
- **WHEN** the user opens space `!abc:s`, which is not known locally, and the hierarchy request fails
- **THEN** the buffer keeps the name `*neoment-space: !abc:s*`

#### Scenario: Joined space name unchanged
- **WHEN** the user opens the joined space `!sp:s`, named `Neovim Brasil`, and the hierarchy loads
- **THEN** the buffer is still named `*neoment-space: Neovim Brasil*`

### Requirement: Space name
The space name SHALL be the room's local display name when the space is joined or invited. Otherwise it SHALL be the non-empty `name` of the space's own hierarchy entry, else that entry's non-empty `canonical_alias`, else the room ID. The space buffer SHALL use this name for its title line, its buffer name and the name of the avatar opened with `o`.

#### Scenario: Unjoined space title
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has `name` `Plugins`
- **THEN** the title line of the space buffer is `Plugins`, not `!abc:s`

#### Scenario: Unjoined space avatar file name
- **WHEN** the space `!abc:s` is not known locally, its hierarchy entry has `name` `Plugins` and a WebP `mxc://` avatar, and the user presses `o`
- **THEN** the attachment handler gets `:filename` `Plugins.webp`

#### Scenario: Canonical alias fallback
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has an empty `name` and `canonical_alias` `#plugins:s`
- **THEN** the space name is `#plugins:s`

#### Scenario: No name in the hierarchy
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has neither a non-empty `name` nor a non-empty `canonical_alias`
- **THEN** the space name is `!abc:s`

#### Scenario: Joined space keeps its local name
- **WHEN** the space `!sp:s` is joined with display name `Neovim Brasil` and its hierarchy entry has `name` `Other`
- **THEN** the title line and the buffer name use `Neovim Brasil`

#### Scenario: Another room's entry is not used
- **WHEN** the space `!abc:s` is not known locally and the hierarchy has no entry with `room_id` `!abc:s`
- **THEN** the space name is `!abc:s`, even if the first hierarchy entry has a name

### Requirement: Space topic
The topic shown under `Topic:` in the space buffer SHALL be the local topic when the space is a joined room. Otherwise it SHALL be the `topic` of the space's own hierarchy entry (the entry whose `room_id` is the space ID). No other hierarchy entry SHALL be used. When the resulting topic has no non-blank line, `No topic` is shown.

#### Scenario: Unjoined space topic from the hierarchy
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has `topic` `Plugins for Neovim\n\nSecond line`
- **THEN** the space buffer shows `Plugins for Neovim` and `Second line` under `Topic:`, not `No topic`

#### Scenario: Unjoined space without a hierarchy topic
- **WHEN** the space `!abc:s` is not known locally and its hierarchy entry has no `topic` or an empty `topic`
- **THEN** the space buffer shows `No topic`

#### Scenario: Another room's entry is not used for the topic
- **WHEN** the space `!abc:s` is not known locally and the hierarchy has no entry with `room_id` `!abc:s`, even if the first entry has a `topic`
- **THEN** the space buffer shows `No topic`

#### Scenario: Joined space keeps its local topic
- **WHEN** the space `!sp:s` is joined with local topic `Line one` and its hierarchy entry has `topic` `Other`
- **THEN** the space buffer shows `Line one` under `Topic:`

#### Scenario: Joined space with an empty local topic
- **WHEN** the space `!sp:s` is joined with an empty local topic and its hierarchy entry has `topic` `Other`
- **THEN** the space buffer shows `No topic`

### Requirement: Joined space item opens as a space
After joining an unjoined item of the space buffer whose `room_type` is `m.space`, the client SHALL open it in the space buffer, even when sync does not have the room's state yet. Any other joined item opens in its room buffer.

#### Scenario: Join a sub-space from space
- **WHEN** the user confirms Join on an unjoined sub-space and the join succeeds before sync knows the room
- **THEN** the space buffer of the sub-space opens, not a room buffer

#### Scenario: Join a room from space
- **WHEN** the user confirms Join on an unjoined room that is not a space
- **THEN** the room buffer of that room opens

### Requirement: Preview badge
A tree line of a room (not a space) that the user has not joined and whose hierarchy entry has `world_readable: true` SHALL show an inline `Preview` bubble after the `Suggested` bubble (when present) and before the name. The root line SHALL never show it.

#### Scenario: World readable child
- **WHEN** the hierarchy entry of `!geral:s` has `world_readable: true` and the user has not joined it
- **THEN** the line of `!geral:s` shows the `Preview` bubble before `geral`

#### Scenario: Joined child
- **WHEN** the user has joined the world-readable `!geral:s`
- **THEN** its line shows the `Joined` bubble and no `Preview` bubble

#### Scenario: Not world readable
- **WHEN** the hierarchy entry of `!dev:s` has no `world_readable`, or `world_readable: false`
- **THEN** its line shows no `Preview` bubble

### Requirement: Preview from the space buffer
`p` on a tree line SHALL preview the room of that line without joining (see room-preview), passing the `via` servers from the line's `m.space.child` entry, and its `join_rule` and canonical alias from the hierarchy entry for a later join or knock. On a non-item line `p` SHALL show `No room or space under the cursor` and send no request.

#### Scenario: Preview a child
- **WHEN** point is on the line of `!geral:s`, whose `m.space.child` content has `via` `["s2"]`, and the user presses `p`
- **THEN** the room summary request for `!geral:s` has `s2` among its `via` servers and the preview of `!geral:s` opens

#### Scenario: Join from that preview
- **WHEN** the user then presses `j` in that preview and picks Join
- **THEN** the join request's `via` contains `s2`

#### Scenario: No item at point
- **WHEN** point is on the `Topic:` line and the user presses `p`
- **THEN** `No room or space under the cursor` is shown and no request is sent

### Requirement: Space preview of joined rooms, spaces and unreadable rooms
`p` on a room the user joined SHALL open the room, and on a space line SHALL open that space's buffer. When the item's hierarchy entry has `world_readable: false`, `p` SHALL offer to join or knock as the preview does for a room that cannot be previewed, without requesting messages.

#### Scenario: Unreadable child
- **WHEN** the hierarchy entry of `!dev:s` has `world_readable: false` and `join_rule` `public`, and the user presses `p` on its line
- **THEN** no `/messages` request is sent and `This room can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Preview a joined child
- **WHEN** the user has joined `!geral:s` and presses `p` on its line
- **THEN** the room buffer of `!geral:s` opens

#### Scenario: Preview a sub-space
- **WHEN** the user presses `p` on the line of the sub-space `!sub:s`
- **THEN** the space buffer of `!sub:s` opens and no join request is sent

### Requirement: Create a space
`neoment-create-space`, also `C` or `c s` in the room list and the `neoment-command` subcommand `create_space`, SHALL create a new space from minibuffer answers (see "Space creation prompts"). Without an active session it SHALL show `Not logged in` and ask nothing. Before the request it SHALL show `Creating space <name>...`.

#### Scenario: Create while logged out
- **WHEN** the user runs `neoment-create-space` without a session
- **THEN** `Not logged in` is shown, no prompt is shown and no request is sent

#### Scenario: Create from the room list
- **WHEN** the user presses `C` or `c s` in the room list
- **THEN** `neoment-create-space` runs and asks `Space name: `

#### Scenario: Create from neoment-command
- **WHEN** the user picks `create_space` in `neoment-command`
- **THEN** `neoment-create-space` runs

### Requirement: Space creation prompts
Creating a space SHALL ask, in order: `Space name: `, `Space topic (empty to skip): `, and `Space visibility:` with the choices `i` (invite only) and `p` (public). When creating a subspace, the visibility prompt SHALL also offer, listed first, `s` (space members), described as `Members of <parent name> can join`; creating a top-level space SHALL NOT offer it. For public only, it SHALL then ask `Space address (e.g. my-space): `. Quitting any prompt SHALL send no request.

#### Scenario: Private space prompts
- **WHEN** the user answers `Emacs`, an empty topic, and `i`
- **THEN** no address is asked and the space is created as private

#### Scenario: Public space prompts
- **WHEN** the user answers `Emacs`, `All about Emacs`, `p`, and `emacs-br`
- **THEN** the space is created as public with the address localpart `emacs-br`

#### Scenario: Top-level visibility choices
- **WHEN** the user runs `neoment-create-space` and reaches `Space visibility:`
- **THEN** the choices are `i` (invite only) and `p` (public) only

#### Scenario: Subspace visibility choices
- **WHEN** the user presses `C` in the buffer of `!sp:s` (`Neovim Brasil`) and reaches `Space visibility:`
- **THEN** the choices are, in order, `s` (space members, `Members of Neovim Brasil can join`), `i` (invite only) and `p` (public), and answering `s` asks no address

#### Scenario: Prompt quit
- **WHEN** the user presses `C-g` at the visibility prompt
- **THEN** no request is sent

### Requirement: Space creation input checks
A name that is empty or only whitespace SHALL show `The space name cannot be empty` and send no request. The name and topic are sent trimmed. An address that is empty after trimming, or contains `#`, `:` or whitespace, SHALL show `The space address must be a name like my-space, without # or :server` and send no request.

#### Scenario: Empty name
- **WHEN** the user answers `   ` to `Space name: `
- **THEN** `The space name cannot be empty` is shown, no further prompt is shown and no request is sent

#### Scenario: Full alias given as address
- **WHEN** the user answers `#emacs:s` to `Space address (e.g. my-space): `
- **THEN** `The space address must be a name like my-space, without # or :server` is shown and no request is sent

### Requirement: Space creation request
The client SHALL send `POST /_matrix/client/v3/createRoom` with `name`, `topic` only when non-empty, `creation_content` `{"type":"m.space"}`, and `power_level_content_override` `{"events_default":100}`. A private space SHALL have `preset` `private_chat` and `visibility` `private`. A public space SHALL have `preset` `public_chat`, `visibility` `public` and `room_alias_name` set to the address. For a space-members subspace see "Subspace join rule".

#### Scenario: Private space body
- **WHEN** the user creates the private space `Emacs` without topic
- **THEN** the body has `name` `Emacs`, `preset` `private_chat`, `visibility` `private`, `creation_content.type` `m.space` and `power_level_content_override.events_default` 100, and has no `topic` and no `room_alias_name`

#### Scenario: Public space body
- **WHEN** the user creates the public space `Emacs`, topic `All about Emacs`, address `emacs-br`
- **THEN** the body has `topic` `All about Emacs`, `preset` `public_chat`, `visibility` `public` and `room_alias_name` `emacs-br`

### Requirement: Space creation result
On success the client SHALL show `Created space <name>` and open the new space's buffer next to the room list. On failure it SHALL show `Error creating space: <e>`, `<e>` being the server's message, and open no buffer. An answer without a room id is a failure (see room-creation, "Create room request"): `<e>` is `No room id in the answer` and the space is not recorded as created in this session.

#### Scenario: Space created
- **WHEN** the server answers the creation with `{"room_id":"!new:s"}`
- **THEN** `Created space Emacs` is shown and the space buffer of `!new:s` opens and fetches its hierarchy

#### Scenario: Alias taken
- **WHEN** the server answers `400` with `M_ROOM_IN_USE` and error `Room alias already taken`
- **THEN** `Error creating space: Room alias already taken` is shown and no space buffer opens

#### Scenario: Space answer without a room id
- **WHEN** the server answers the creation of the space `Emacs` with a body that has no `room_id`
- **THEN** `Error creating space: No room id in the answer` is shown, no buffer opens and the space is not recorded as created in this session

### Requirement: Create a subspace
`C` or `c s` in a space buffer SHALL create a subspace of the buffer's space with the same prompts, checks and request as "Create a space", plus the `s` (space members) choice. Before any prompt it SHALL refuse with `Join this space to create a subspace in it` when the user is not a member of the space (see "Subspace membership"), and with `You do not have permission to manage rooms in this space` when the user may not manage its children (see "Space management permission").

#### Scenario: Not a member
- **WHEN** the user presses `C` in the buffer of space `!sp:s`, which the user has not joined
- **THEN** `Join this space to create a subspace in it` is shown, no prompt is shown and no request is sent

#### Scenario: No permission
- **WHEN** the user presses `C` in the buffer of `!sp:s` and may not manage its children
- **THEN** `You do not have permission to manage rooms in this space` is shown, no prompt is shown and no request is sent

#### Scenario: Create a subspace with the creation prefix
- **WHEN** the user presses `c s` in the buffer of `!sp:s`, a space the user has joined and may manage
- **THEN** the space creation prompts start, as with `C`, and the subspace is created in `!sp:s`

### Requirement: Subspace membership
For "Create a subspace", a space the same user created in this session SHALL count as joined while sync has not delivered it yet. Any other space not known locally, such as an unjoined space previewed in a space buffer, SHALL NOT count as joined.

#### Scenario: Previewed space
- **WHEN** the user presses `C` in the buffer of `!abc:s`, an unjoined space that is not known locally
- **THEN** `Join this space to create a subspace in it` is shown, no prompt is shown and no request is sent

#### Scenario: Space just created
- **WHEN** the user creates the space `!new:s` and presses `C` in its space buffer before sync delivers it
- **THEN** the creation prompts start and the subspace is created in `!new:s`

### Requirement: Subspace parent link
The creation request of a subspace SHALL carry, in `initial_state`, the state event `m.space.parent` with state key the parent space id and content `{"via":[<user's server>],"canonical":true}`.

#### Scenario: Parent in initial state
- **WHEN** the user, on server `s`, creates a subspace in the buffer of `!sp:s`
- **THEN** the body's `initial_state` holds `{"type":"m.space.parent","state_key":"!sp:s","content":{"via":["s"],"canonical":true}}`

### Requirement: Subspace join rule
A subspace created with `s` (space members) SHALL have `preset` `private_chat`, `visibility` `private`, no `room_alias_name` and no `room_version`. Its `initial_state` SHALL hold, after the `m.space.parent` event, `m.room.join_rules` with state key `""` and content `{"join_rule":"restricted","allow":[{"type":"m.room_membership","room_id":<parent id>}]}`, so members of the parent can join without an invite. For `i` and `p` no join rules event SHALL be sent.

#### Scenario: Space-members subspace
- **WHEN** the user, on server `s`, creates the subspace `Docs` in the buffer of `!sp:s` and answers `s` at `Space visibility:`
- **THEN** the body has `preset` `private_chat`, `visibility` `private`, no `room_alias_name`, and `initial_state` is `[{"type":"m.space.parent","state_key":"!sp:s","content":{"via":["s"],"canonical":true}},{"type":"m.room.join_rules","state_key":"","content":{"join_rule":"restricted","allow":[{"type":"m.room_membership","room_id":"!sp:s"}]}}]`

#### Scenario: Invite-only subspace
- **WHEN** the user creates a subspace in `!sp:s` and answers `i`
- **THEN** `initial_state` holds only the `m.space.parent` event

### Requirement: Subspace child link
After the subspace is created, the client SHALL send `PUT /rooms/<parent>/state/m.space.child/<new>` with `{"via":[<user's server>]}`. On success it shows `Created space <name> in <parent name>`, reloads the parent's space buffer and opens the new space's buffer. On failure it shows `Created space <name>, but could not add it to <parent name>: <e>` and still opens the new space's buffer. A failed creation sends no child request.

#### Scenario: Subspace added
- **WHEN** the subspace `Docs` is created as `!new:s` in `!sp:s` (`Neovim Brasil`)
- **THEN** `PUT /rooms/!sp:s/state/m.space.child/!new:s` with `{"via":["s"]}` is sent, `Created space Docs in Neovim Brasil` is shown, the hierarchy of `!sp:s` is fetched again and the space buffer of `!new:s` opens

#### Scenario: Child link refused
- **WHEN** the subspace is created and the child request returns `403` with error `Forbidden`
- **THEN** `Created space Docs, but could not add it to Neovim Brasil: Forbidden` is shown and the space buffer of `!new:s` opens

#### Scenario: Parent buffer killed
- **WHEN** the buffer of `!sp:s` is killed before the creation and child requests answer
- **THEN** no error is signalled, `Created space Docs in Neovim Brasil` is shown and the space buffer of `!new:s` opens

#### Scenario: Subspace creation fails
- **WHEN** the creation request of a subspace returns `400`
- **THEN** `Error creating space: <e>` is shown and no `m.space.child` request is sent

### Requirement: Create a room from the space buffer
`c r` in the space buffer SHALL create a room as a child of the buffer's space (see room-creation, "Create a room in a space"), whatever line point is on. `c` SHALL be a prefix key for creation commands in the space buffer; `c s` creates a subspace, like `C` (see "Create a subspace").

#### Scenario: Create in the space
- **WHEN** the user presses `c r` in the space buffer of `!sp:s`, with point on the line of a child room
- **THEN** the room is created as a child of `!sp:s`, not of the child room on that line

#### Scenario: No permission from the key
- **WHEN** the user presses `c r` and may not manage the children of the buffer's space
- **THEN** `You do not have permission to manage rooms in this space` is shown and no prompt is shown

#### Scenario: Previewed space from the key
- **WHEN** the user presses `c r` in the buffer of `!abc:s`, an unjoined space that is not known locally
- **THEN** `Join this space to create a room in it` is shown, no prompt is shown and no request is sent

### Requirement: Space badge edges match the line
In graphical frames that can display SVG images, the left cap, content background and right cap of every `Joined`, `Suggested` and `Preview` bubble in the space tree SHALL cover the same rows, from the top to the bottom of its tree line, measured in the window that shows the space buffer, in any frame. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The line text SHALL stay unchanged.

#### Scenario: Badges in a graphical frame
- **WHEN** a space buffer whose tree has a joined, a suggested and a world-readable room is shown in a graphical frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of each `Joined`, `Suggested` and `Preview` bubble have the same top and bottom as its content background, and each tree line's text is the same as before

#### Scenario: Several badges on one line
- **WHEN** a tree line shows both the `Joined` and the `Suggested` bubble
- **THEN** both bubbles' caps span the same rows

#### Scenario: Taller characters on the line
- **WHEN** a room name or topic on a tree line is drawn with a font taller than the default font, such as an emoji
- **THEN** the caps of that line's bubbles span the taller line

#### Scenario: Terminal or no SVG
- **WHEN** the space buffer is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the bubbles use the edge characters as glyphs, as before, with no `display` property on them

### Requirement: Space buffer re-rendered for its window
The space buffer SHALL be rendered again from the hierarchy it already has, without requesting it again, once a window first shows it after it was rendered while hidden, and after a `text-scale-mode` change while a graphical window shows it. Point SHALL stay on the same item, as in Point across re-renders, and an avatar that was shown SHALL be shown again, once. The window that shows the buffer SHALL keep its start on the same line, not counting the avatar line.

#### Scenario: Hierarchy loaded while hidden
- **WHEN** the hierarchy of a space finishes loading while its buffer is hidden, and a window in a graphical frame with SVG support then shows the buffer
- **THEN** the buffer is rendered again once with no new hierarchy request, and its bubbles' caps span their lines in that window

#### Scenario: Text scale change
- **WHEN** the user presses `C-x C-+` or `C-x C--` in a space buffer shown in a graphical frame
- **THEN** the buffer is re-rendered once with no new hierarchy request, the caps take the new line height, point stays on its item, and the buffer shows at most one avatar

#### Scenario: Scrolled window
- **WHEN** the space buffer is scrolled down in its window and is re-rendered from the cached hierarchy
- **THEN** the window start stays on the same line, not counting the avatar line, and point stays on its item

#### Scenario: Still loading
- **WHEN** the text scale changes in a space buffer that still shows `Loading space...`
- **THEN** the buffer text is unchanged

#### Scenario: Terminal frame
- **WHEN** the text scale changes in a space buffer shown only in a terminal frame
- **THEN** no re-render is scheduled
