# rooms-list Specification

## Purpose

Provides the main navigation surface. A side window lists every room in sections with icons, relative times, unread badges and last-message previews, and offers per-room actions. Room pickers give quick access from anywhere.

## Requirements

### Requirement: Rooms list window
The room list SHALL live in a buffer named ` *neoment-rooms*` (with a leading space), which hides it from normal buffer switching. It SHALL be shown in a dedicated, fixed-width left side window, `min(50, floor(20% of frame width))` columns wide, with the current line highlighted and no line numbers. `neoment-toggle-rooms-list` SHALL close the window if it exists and open it otherwise.

#### Scenario: Toggle
- **WHEN** the room list window is visible and the user runs `neoment-toggle-rooms-list`
- **THEN** the window closes

#### Scenario: Width on a 300-column frame
- **WHEN** the frame is 300 columns wide
- **THEN** the side window is 50 columns wide

#### Scenario: Hidden buffer name
- **WHEN** the room list is open
- **THEN** its buffer is named ` *neoment-rooms*` and does not appear among the candidates of `switch-to-buffer`

### Requirement: Opening rooms from the list
Opening a room or info buffer from the list SHALL create a window to the right with the remaining width when the list is the only window. Otherwise it SHALL reuse the window to the right of the list.

#### Scenario: List is the only window
- **WHEN** the user opens a room while only the list window exists
- **THEN** a new window to the right shows the room

### Requirement: Empty states
Before any sync the buffer SHALL show only `No sync yet`. During the first sync it SHALL show `Syncing...`.

#### Scenario: First sync in progress
- **WHEN** the first sync has not completed
- **THEN** the buffer shows `Syncing...`

### Requirement: Header lines
Line 1 SHALL be `"─" * floor(n/2) + " Neoment " + "─" * ceil(n/2)` with `n = width - 9`. Line 2 SHALL be a bubble `<display name> │ <icon> <presence>`, then two spaces and the sync status. Line 3 SHALL be empty.
- Presence: online `●`, unavailable `◐`, otherwise `○ offline`.
- Sync status: never synced → `◇ connecting` / `◇ offline`; under 60 s → `● synced`; under 1 h → `● <m>m ago`; otherwise `○ HH:MM`.

#### Scenario: Recently synced
- **WHEN** the last sync was 10 s ago and presence is online
- **THEN** line 2 contains `● online` and `● synced`, with the synced icon in the success face

#### Scenario: Title width
- **WHEN** the window is 30 columns wide
- **THEN** line 1 is 10 `─`, ` Neoment `, 11 `─`

### Requirement: Sections and classification
Each room SHALL appear in exactly one section, chosen by this priority:
1. open in a buffer → Buffers
2. favourite → Favorites
3. DM → People
4. low priority → Low priority
5. a space that is not a child of another space → Spaces
6. otherwise → Rooms

Invited rooms go to Invited. Exception: while hidden (see "Superseded rooms are hidden"), a superseded room SHALL appear in no section unless it is open, then under Buffers.

#### Scenario: Favourite DM open in buffer
- **WHEN** a favourite DM room is open in a buffer
- **THEN** it appears only under Buffers

#### Scenario: No invites
- **WHEN** there are no invited rooms
- **THEN** no Invited section is rendered

#### Scenario: Hidden superseded room
- **GIVEN** `!old:s` is superseded by the joined `!new:s`, superseded rooms are hidden, and `!old:s` is not open in a buffer
- **WHEN** the room list renders
- **THEN** `!old:s` appears in no section

### Requirement: Ordering
Spaces SHALL be sorted by name (case-insensitive, ties by id). The other sections SHALL order rooms in three groups: first rooms with unread highlights or notifications, then other unread rooms, then read rooms. Within each group, the most recent activity SHALL come first. Highlights and notifications SHALL share the first group and SHALL NOT be ranked against each other.

#### Scenario: Unread before recent
- **WHEN** room A is read with activity 1 min ago and room B is unread with activity 1 h ago
- **THEN** B is listed before A

#### Scenario: Notifications before unread
- **WHEN** room A is unread without counts and has activity 1 min ago, and room B has 1 unread notification and activity 1 h ago
- **THEN** B is listed before A

#### Scenario: Highlights before unread
- **WHEN** room A is unread without counts and has activity 1 min ago, and room B has 1 unread highlight and activity 1 h ago
- **THEN** B is listed before A

#### Scenario: Counts rank first even when read
- **WHEN** room A is unread without counts and has activity 1 min ago, and room B has 1 unread notification, activity 1 h ago, and its read marker on its last event
- **THEN** B is listed before A

#### Scenario: Highlights and notifications ordered by activity
- **WHEN** room A has 1 unread highlight and activity 1 h ago, and room B has 1 unread notification and activity 1 min ago
- **THEN** B is listed before A

#### Scenario: Full ordering within a section
- **WHEN** a section holds a read room with activity 1 min ago, an unread room with activity 5 min ago, and a room with notifications with activity 1 h ago
- **THEN** they are listed as: the room with notifications, the unread room, the read room

### Requirement: Room line format
A room line SHALL be: 2 spaces of indent per level, the icon (space/DM/room) and 2 spaces, then the name (`Space/Room` with `space_room` format outside Spaces), then ` <relative time>`, ` <badge>`, and ` <space name>` with `room_space` format outside Spaces. Relative time is `now`, `<m>m`, `<h>h`, `<d>d`, or `dd/mm` from 7 days on. The badge needs last activity: highlights → bell (error face), notifications → dot-circle (warning face), unread → `•` (info face).

#### Scenario: Highlighted room
- **WHEN** a room has 1 highlight and activity 5 minutes ago
- **THEN** its line ends with ` 5m 󰵛`, the bell in the error face

#### Scenario: Old activity
- **WHEN** a room's last activity is 10 days ago on 13 November
- **THEN** its time shows `13/11`

### Requirement: Room line faces
Rooms in buffers SHALL use `neoment-buffer-room`, or `neoment-buffer-room-unread` when they have counts. Other rooms with counts SHALL use `neoment-room-unread`. Icons SHALL use `neoment-room-icon-buffer`, `neoment-room-icon-unread` or `neoment-room-icon`.

#### Scenario: Unread room icon
- **WHEN** a room not in a buffer is unread
- **THEN** its icon has the face `neoment-room-icon-unread`

### Requirement: Last message preview
Except for spaces, each room SHALL have a preview line according to `neoment-rooms-display-last-message`:
- `message`: `<indent>  │ <content>`
- `sender_message`: two lines, sender then content
- `sender_message_inline`: `<sender>: <content>`
- `no`: no preview

Content is at most 40 columns (39 + `…`), with newlines turned into spaces; empty text with an attachment shows `<type icon> <filename or label>`. The sender is at most 15 columns (14 + `…`). Preview lines MUST NOT select a room.

#### Scenario: Long message
- **WHEN** the last message is 60 characters long
- **THEN** the preview shows its first 39 characters followed by `…`

#### Scenario: Cursor on preview
- **WHEN** the user presses RET on a preview line
- **THEN** `No room found on this line. Position the cursor directly over the room name.` is shown

### Requirement: Attachment preview without a file name
When the last message's text is empty and its attachment has no file name (missing or empty), the preview content SHALL be `<type icon> <label>` instead of nothing. The label SHALL be `Sticker` for a sticker, otherwise `Image`, `File`, `Audio`, `Video` or `Location` by attachment type, and `File` for any other type. An attachment with a file name SHALL keep showing `<type icon> <filename>`.

#### Scenario: Sticker with no text and no file name
- **WHEN** the last message is an `m.sticker` with an empty body, `info.mimetype` `image/webp` and no `filename`
- **THEN** the room's preview line shows the image icon followed by ` Sticker`

#### Scenario: Attachment with no text and no file name
- **WHEN** the last message is an `m.file` (or `m.image`, `m.audio`, `m.video`) with an empty body and no `filename`
- **THEN** the preview shows that type's icon followed by ` File` (or ` Image`, ` Audio`, ` Video`)

#### Scenario: Attachment with an empty file name
- **WHEN** the last message has an empty body and a video attachment whose `filename` is `""`
- **THEN** the preview shows the video icon followed by ` Video`

#### Scenario: Attachment with a file name and no text
- **WHEN** the last message has an empty body and an image attachment named `cat.png`
- **THEN** the preview shows the image icon followed by ` cat.png`

#### Scenario: Location with no text
- **WHEN** the last message is an `m.location` with an empty body
- **THEN** the preview shows the location icon followed by ` Location`

### Requirement: Spaces tree
The Spaces section SHALL show each space as `<indent><arrow> <name>`, folded by default. Its children are the rooms the user belongs to, nested recursively one indent level deeper, except superseded rooms while they are hidden (see "Superseded rooms are hidden"). Fold state is keyed by space id.

#### Scenario: Expand space
- **WHEN** the user presses TAB on a folded space line
- **THEN** its joined child rooms and sub-spaces appear indented below it

### Requirement: Persistent folding
TAB SHALL toggle the fold of the section or space on the current line. On any other line it SHALL show `No section found on this line. Position the cursor over a section title.`. Fold state SHALL be saved to `ui_state.json` and restored in later sessions.

#### Scenario: Fold survives restart
- **WHEN** the user folds People and restarts Emacs
- **THEN** People is still folded

### Requirement: Rooms list room actions
In `neoment-rooms-mode`, these keys SHALL act on the room on the current line:
- RET opens the room or space, or answers an invite
- `a`/`l` toggle the `m.favourite`/`m.lowpriority` tags
- `d` toggles `is_direct` locally only
- `i` opens room info
- `N` opens the room notification settings
- `r` toggles read
- `u` refreshes room state

Without a room on the line, actions SHALL show `No room found on this line. Position the cursor directly over the room name.`.

#### Scenario: Favourite an invite
- **WHEN** the user presses `a` on an invited room
- **THEN** `You cannot add an invited room to favorites.` is shown

#### Scenario: Toggle direct locally
- **WHEN** the user presses `d` on a non-DM room
- **THEN** `<name> marked as direct` is shown and no request is sent

#### Scenario: Room settings for invite
- **WHEN** the user presses `N` on an invited room
- **THEN** `Notification settings are available after joining the room.` is shown

### Requirement: Rooms list general keys
In `neoment-rooms-mode`, these keys SHALL be bound:
- `q` closes the window
- `f`/`F` open the pickers
- `n`/`p` move to the next/previous room, space or section line, skipping preview lines
- `M-n` opens the global notification settings
- `s` changes presence
- `/` opens the room directory
- `C` creates a space
- `P` opens the user's profile
- `c r` creates a room (see room-creation) and `c s` creates a space, like `C`; `c` is a prefix key for creation commands

#### Scenario: Close the rooms list
- **WHEN** the user presses `q` in the rooms list
- **THEN** the rooms list window is closed

#### Scenario: Open the room directory
- **WHEN** the user presses `/` in the rooms list
- **THEN** the room directory opens next to the rooms list

#### Scenario: Create a space from the rooms list
- **WHEN** the user presses `C` in the rooms list, on any line
- **THEN** the space creation prompts start, whatever room is on the line

#### Scenario: Open the profile
- **WHEN** the user presses `P` in the rooms list, on any line
- **THEN** the profile buffer opens in the window next to the rooms list and that window is selected

#### Scenario: Create a room from the rooms list
- **WHEN** the user presses `c r` in the rooms list, with point on any line
- **THEN** the create room command starts with the prompt `Room name: `, and the room it creates is not a child of any space

#### Scenario: Create a space with the creation prefix
- **WHEN** the user presses `c s` in the rooms list, on any line
- **THEN** the space creation prompts start, as with `C`

### Requirement: Rooms list command menu key
In `neoment-rooms-mode`, `M` SHALL open the Neoment command menu (`neoment-menu`) on any line, whatever room is at point. The key SHALL be bound in the room list keymap itself, so that `?` (`describe-mode`) lists it.

#### Scenario: Open the command menu from the rooms list
- **WHEN** the user presses `M` in the rooms list, with point on any line
- **THEN** the Neoment command menu opens, whatever room is on the line, and its keys (for example `L` "Log out" or `j` "Join room, alias or user") can be pressed next

#### Scenario: Key shown in the mode help
- **WHEN** the user presses `?` in the rooms list
- **THEN** the help lists `M` bound to `neoment-menu`

### Requirement: Room list navigation
`n`/`p` SHALL move to the start of the next/previous line that has a room, a space or a section header, skipping preview and blank lines. With nothing further in that direction they SHALL show `No more rooms in this direction`.

#### Scenario: Skip preview line
- **WHEN** the cursor is on a room that has a preview line and the user presses `n`
- **THEN** the cursor lands on the next room's line, not on the preview

#### Scenario: End of list
- **WHEN** the cursor is on the last room and the user presses `n`
- **THEN** `No more rooms in this direction` is shown

### Requirement: Toggle read state
`r` SHALL mark an unread room (highlights, notifications, or the unread rule) as read with a private `m.read.private` receipt on the last activity event, and show `Room '<n>' marked as read`. When the receipt succeeds, the room's highlight and notification counts SHALL be set to 0 locally, so the room leaves the notifications group before the next sync. Otherwise it SHALL set the marked unread flag (see Marked unread flag writes) and show `Room '<n>' marked as unread`.

#### Scenario: Mark read room as unread
- **WHEN** the user `@me:s` presses `r` on the read room `!r:s`
- **THEN** a `PUT` to `/_matrix/client/v3/user/%40me%3As/rooms/%21r%3As/account_data/m.marked_unread` with `{"unread": true}` is sent, no `/send/` request is sent, and `Room 'dev' marked as unread` is shown

#### Scenario: Mark as read clears counts
- **WHEN** the user presses `r` on a room with 1 unread notification and the receipt succeeds
- **THEN** the room has no highlights or notifications and is no longer listed in the notifications group

### Requirement: Marked unread flag writes
The room list SHALL set the marked unread flag as room account data with `PUT /user/<u>/rooms/<r>/account_data/m.marked_unread`, user and room ids URL-encoded, never as a timeline event: `{unread:true}` on mark as unread, and `{unread:false}` on mark as read when the room was marked unread. A failure SHALL show `Failed to mark room '<n>' as unread: <e>` or `Failed to mark room '<n>' as read: <e>`, and a failed mark as unread SHALL leave the room read.

#### Scenario: Mark as unread fails
- **WHEN** the user presses `r` on the read room `dev` and the account data request fails with `M_FORBIDDEN`
- **THEN** `Failed to mark room 'dev' as unread: M_FORBIDDEN` is shown and the room stays read

#### Scenario: Mark as read clears the marked unread flag
- **WHEN** the user presses `r` on a room that was marked unread
- **THEN** a `PUT` to `/user/<u>/rooms/<r>/account_data/m.marked_unread` with `{"unread": false}` is sent along with the private receipt

### Requirement: Change presence
`s` SHALL prompt `Change status (current: <x>):` with `● online`, `◐ unavailable` and `○ offline`. It SHALL store the choice as the desired presence and show `Status will change to '<x>' on next sync`.

#### Scenario: Go unavailable
- **WHEN** the user picks unavailable
- **THEN** the next sync uses `set_presence=unavailable`

### Requirement: Refresh room state
`u` SHALL show `Refreshing state for <n>...` and `GET /rooms/<r>/state`, applying only tombstone, name, topic, avatar, canonical_alias, space.child, power_levels, create, join_rules, history_visibility and guest_access. The fetched state MUST NOT add timeline state messages. It then shows `State updated for <n>` or `No new state for <n>`. `<n>` SHALL be the room's display name, not its raw `name`. When the state changed, an open room info buffer of that room SHALL be re-rendered.

#### Scenario: No change
- **WHEN** the fetched state matches local state
- **THEN** `No new state for <n>` is shown

#### Scenario: Room named only by its alias
- **WHEN** the user presses `u` on a room with no explicit name and alias `#dev:s`
- **THEN** `Refreshing state for #dev:s...` is shown

#### Scenario: Refresh of an open room adds no messages
- **WHEN** the room is open and `u` fetches a state with a changed `m.room.topic` and an `m.room.canonical_alias`
- **THEN** the topic is updated and the room's timeline has no new state message

#### Scenario: Avatar changed
- **WHEN** the room's stored avatar is `mxc://s/old` and `u` fetches an `m.room.avatar` event with `url` `mxc://s/new`
- **THEN** the room's avatar becomes `mxc://s/new`, `State updated for <n>` is shown, and the room's timeline has no new state message

#### Scenario: Avatar removed
- **WHEN** the room's stored avatar is `mxc://s/old` and `u` fetches an `m.room.avatar` event with empty content
- **THEN** the room has no avatar, `State updated for <n>` is shown, and the room info shows `No image`

#### Scenario: Avatar unchanged
- **WHEN** the room's stored avatar is `mxc://s/a` and `u` fetches only an `m.room.avatar` event with `url` `mxc://s/a`
- **THEN** `No new state for <n>` is shown

#### Scenario: Open room info is re-rendered
- **WHEN** the room info buffer of the room is open and `u` fetches a changed `m.room.avatar`
- **THEN** that buffer is re-rendered and shows the new avatar state

#### Scenario: History visibility changed
- **WHEN** the room's history visibility is `shared` and `u` fetches an `m.room.history_visibility` event with `joined`
- **THEN** the room's history visibility becomes `joined` and `State updated for <n>` is shown

#### Scenario: Guest access changed
- **WHEN** the room's guest access is `forbidden` and `u` fetches an `m.room.guest_access` event with `can_join`
- **THEN** the room's guest access becomes `can_join` and `State updated for <n>` is shown

### Requirement: Refresh room state refuses invites
On an invited room, `u` SHALL show `You cannot refresh the state of an invited room.`. It MUST NOT send a request and MUST NOT add the invited room to the joined rooms. For invited rooms, this requirement takes precedence over "Refresh room state".

#### Scenario: Refresh an invite
- **WHEN** the user presses `u` on an invited room
- **THEN** `You cannot refresh the state of an invited room.` is shown, no request is sent, and the invited room is not added to the joined rooms

### Requirement: Room pickers
`neoment-pick-room` (prompt `Select a room:`) and `neoment-pick-open-room` (prompt `Select an open room:`, or `No open rooms` when there are none) SHALL show spaces as `󰴖  <name>` and rooms as `<icon>  <Space/Name> [<time>] <badge>`, with time and badge only when there is activity. The picker functions SHALL be customisable and default to `completing-read`.

#### Scenario: No open rooms
- **WHEN** no room buffers are open and the user runs `neoment-pick-open-room`
- **THEN** `No open rooms` is shown

### Requirement: Point after re-render
When the room list re-renders, point SHALL move to the line of the room or section header it was on, and the window start SHALL stay on the same line number unless that leaves point outside the window. When the room is shown in more than one section, point SHALL go to its line in the section point was in, if the room is still shown there, and otherwise to its first line. If that room or header is no longer shown, point SHALL go to the same line number and column as before.

#### Scenario: Sync re-sorts a section
- **GIVEN** point is on room `B` in Rooms
- **WHEN** a sync gives another room newer activity and the list re-renders with `B` one line lower
- **THEN** point is on the line of `B`

#### Scenario: Room opened in a buffer
- **GIVEN** point is on room `B` in Rooms
- **WHEN** `B` is opened in a room buffer and the list re-renders
- **THEN** point is on the line of `B` in Buffers

#### Scenario: Open room under an unfolded space
- **GIVEN** room `C` is open in a buffer, so it is listed in Buffers, and is also listed under an unfolded space in Spaces, and point is on the line of `C` under Spaces
- **WHEN** the list re-renders (a sync, a window resize or `g`)
- **THEN** point is on the line of `C` under Spaces, not on its line in Buffers

#### Scenario: Open room in Buffers stays in Buffers
- **GIVEN** room `C` is open in a buffer and also listed under an unfolded space, and point is on the line of `C` in Buffers
- **WHEN** the list re-renders
- **THEN** point is on the line of `C` in Buffers

#### Scenario: Space child opened from its Spaces line
- **GIVEN** room `C` is listed under an unfolded space and is not open, and point is on the line of `C` under Spaces
- **WHEN** `C` is opened in a room buffer and the list re-renders
- **THEN** point is on the line of `C` under Spaces, not on its line in Buffers

#### Scenario: Space child in Rooms stays in Rooms
- **GIVEN** room `C` is listed under an unfolded space and is not open, and point is on the line of `C` in Rooms
- **WHEN** the list re-renders
- **THEN** point is on the line of `C` in Rooms, not on its line under Spaces

#### Scenario: Room no longer shown
- **GIVEN** point is on room `B`
- **WHEN** the user leaves `B` and the list re-renders without it
- **THEN** point is on the same line number as before

### Requirement: Point stays when a room leaves Buffers
When the room list re-renders and the room under point was in Buffers before but is no longer in Buffers, point SHALL stay on the same line number and column as before, and the window start SHALL stay on the same line number. Point MUST NOT follow the room to its new section. This takes precedence over "Point after re-render".

#### Scenario: Close the chat of a room far down the list
- **GIVEN** room `Z` is open in a buffer, its normal section is Low priority far below the visible part of the list, and point is on `Z` in Buffers
- **WHEN** the user presses `q` in the chat buffer of `Z` and the list re-renders
- **THEN** point is on the same line number as before, near the Buffers section, and the window start has not moved

#### Scenario: Another chat stays open
- **GIVEN** rooms `A` and `Z` are open in buffers, `A` listed first, and point is on `Z`
- **WHEN** the chat of `Z` is closed and the list re-renders
- **THEN** point is on the same line number as before and does not jump to `Z` in its normal section

### Requirement: Rooms opened from server replies wait for a free minibuffer
When a room or space would open next to the list from a server reply (a create, join, invite accept or preview summary) while the minibuffer is active, the client SHALL NOT open it: no window, buffer or focus change and no error. It SHALL show `<name> not opened: minibuffer is busy; open it from the room list`, `<name>` naming the room. Otherwise the room SHALL open as before.

#### Scenario: Space created while the minibuffer is active
- **WHEN** the user runs `neoment-create-space` for `Emacs`, then starts another command that reads from the minibuffer, and the `createRoom` reply with room id `!new:s` arrives while that minibuffer is active
- **THEN** `Created space Emacs` and `Emacs not opened: minibuffer is busy; open it from the room list` are shown, no space buffer opens, the selected window is still the minibuffer window and no error is signalled

#### Scenario: Space created while the minibuffer is inactive
- **WHEN** the `createRoom` reply of `neoment-create-space` for `Emacs` arrives while no minibuffer is active
- **THEN** `Created space Emacs` is shown and the space buffer of `!new:s` opens next to the room list

#### Scenario: Subspace created while the minibuffer is active
- **WHEN** a subspace `Docs` of `Neovim Brasil` is created and the `m.space.child` reply arrives while the minibuffer is active
- **THEN** `Created space Docs in Neovim Brasil` is shown, the parent's space buffer is reloaded, `Docs not opened: minibuffer is busy; open it from the room list` is shown and no space buffer opens

#### Scenario: DM created while the minibuffer is active
- **WHEN** `neoment-join` with `@bob:s` creates a DM and the `createRoom` reply with `!dm:s` arrives while the minibuffer is active
- **THEN** `Created DM with @bob:s` and `@bob:s not opened: minibuffer is busy; open it from the room list` are shown, no room buffer opens and no error is signalled

#### Scenario: DM created while the minibuffer is inactive
- **WHEN** the `createRoom` reply of a DM with `@bob:s` arrives while no minibuffer is active
- **THEN** `Created DM with @bob:s` is shown and `!dm:s` opens

#### Scenario: Room created while the minibuffer is active
- **WHEN** `neoment-create-room` creates `Project X` and the reply arrives while the minibuffer is active
- **THEN** `Created room Project X` and `Project X not opened: minibuffer is busy; open it from the room list` are shown and no room opens

#### Scenario: Join reply while the minibuffer is active
- **WHEN** the user joins `#emacs:s` (from `neoment-join`, the room directory, a space buffer, a preview or an invite) and the join reply arrives while the minibuffer is active
- **THEN** the join's usual success message, if any, is shown, the room is not opened, and a message naming the room ends in `not opened: minibuffer is busy; open it from the room list`

#### Scenario: Synchronous openers are unaffected
- **WHEN** the user opens a room with RET in the room list or with a room picker
- **THEN** the room opens as before

### Requirement: User line bubble edges match the line
In graphical frames that can display SVG images, the left cap, content background and right cap of the user line bubble SHALL cover the same rows, from the top to the bottom of the line, measured in the window that shows the rooms list, in any frame. Each cap SHALL stay one column wide and keep the edge shape and border face colours. The line text SHALL stay unchanged.

#### Scenario: Rooms list in a graphical frame
- **WHEN** the rooms list is shown in a graphical frame with SVG support whose default font is taller than the icon font
- **THEN** both caps of the user line bubble have the same top and bottom as its content background, and the line text, the edge characters, the name, the presence and the sync status, is the same as before

#### Scenario: Taller characters on the row
- **WHEN** the display name or the sync status icon is drawn with a font taller than the default font
- **THEN** the caps span the taller row

#### Scenario: Rendered before it was shown
- **WHEN** the rooms list was rendered while no window showed it, and a window in a graphical frame with SVG support then shows it
- **THEN** the list is rendered again, and the user line caps span the line in that window

#### Scenario: Text scale change
- **WHEN** the user presses `C-x C-+` or `C-x C--` in the rooms list shown in a graphical frame
- **THEN** the list is re-rendered once, the caps take the new line height, and point stays on the same line

#### Scenario: Terminal or no SVG
- **WHEN** the rooms list is shown in a terminal frame, or Emacs cannot display SVG images
- **THEN** the user line bubble uses the edge characters as glyphs, as before, with no `display` property on them

### Requirement: Superseded rooms are hidden
A joined room is superseded when its tombstone names a replacement room and the user is a member of that room. While `neoment-rooms-show-superseded-rooms` is nil (the default), the room list SHALL leave superseded rooms out of every section except Buffers and out of the Spaces tree, and section counts SHALL count only the rooms shown. Other tombstoned rooms SHALL stay in the list.

#### Scenario: Replacement joined
- **GIVEN** `!old:s` is tombstoned with replacement `!new:s`, and the user is a member of both
- **WHEN** the room list renders
- **THEN** `!new:s` is listed, `!old:s` is not, and the Rooms header reads `Rooms (1)` when they are its only rooms

#### Scenario: Replacement not joined
- **GIVEN** `!old:s` is tombstoned with replacement `!new:s`, and the user is not a member of `!new:s`
- **WHEN** the room list renders
- **THEN** `!old:s` is listed in its usual section

#### Scenario: Tombstone without replacement
- **GIVEN** `!old:s` is tombstoned and its tombstone names no replacement room
- **WHEN** the room list renders
- **THEN** `!old:s` is listed in its usual section

#### Scenario: Replacement joined later
- **GIVEN** `!old:s` is listed because the user is not a member of its replacement `!new:s`
- **WHEN** a sync reports that the user joined `!new:s`
- **THEN** the re-rendered list shows `!new:s` and no longer shows `!old:s`

#### Scenario: Superseded room in another section
- **GIVEN** `!old:s` is a favourite, tombstoned with replacement `!new:s`, and the user is a member of `!new:s`
- **WHEN** the room list renders
- **THEN** `!old:s` is not under Favorites and the Favorites count leaves it out

#### Scenario: Superseded space child
- **GIVEN** the expanded space `Top` lists `!old:s` and `!new:s` as children, `!old:s` is tombstoned with replacement `!new:s`, and the user is a member of both
- **WHEN** the room list renders
- **THEN** only `!new:s` is shown below `Top`

#### Scenario: Superseded room open in a buffer
- **GIVEN** `!old:s` is superseded by the joined `!new:s` and `!old:s` is open in a room buffer
- **WHEN** the room list renders
- **THEN** `!old:s` is listed under Buffers

#### Scenario: Unread superseded room
- **GIVEN** `!old:s` is superseded by the joined `!new:s` and has unread highlights
- **WHEN** the room list renders
- **THEN** no line of the list shows `!old:s` or its unread badge

### Requirement: Toggle superseded rooms
In `neoment-rooms-mode`, `U` SHALL run `neoment-rooms-toggle-superseded` on any line. It SHALL flip `neoment-rooms-show-superseded-rooms` for the session, show `Superseded rooms shown` or `Superseded rooms hidden`, and re-render the list. While the option is non-nil, superseded rooms SHALL be listed as any other room.

#### Scenario: Show superseded rooms
- **GIVEN** `!old:s` is superseded by the joined `!new:s` and superseded rooms are hidden
- **WHEN** the user presses `U` in the room list, on any line
- **THEN** `Superseded rooms shown` is shown and both `!old:s` and `!new:s` are listed in their usual sections

#### Scenario: Hide them again
- **GIVEN** superseded rooms are shown
- **WHEN** the user presses `U` in the room list
- **THEN** `Superseded rooms hidden` is shown and superseded rooms are left out again

#### Scenario: Point on a room that gets hidden
- **GIVEN** superseded rooms are shown and point is on the `!old:s` line
- **WHEN** the user presses `U`
- **THEN** `!old:s` is no longer listed and point stays on the same line number, as for any room that leaves the list

#### Scenario: Hidden room stays reachable
- **GIVEN** superseded rooms are hidden and `!old:s` is superseded
- **WHEN** the user runs `neoment-pick-room`
- **THEN** `!old:s` is among the candidates

### Requirement: Section visibility and headers
Favorites, People, Rooms and Low priority SHALL always be shown. Invited, Buffers and Spaces SHALL only appear when not empty. Headers read `<arrow> <icon>  <Name> (<n>)`, and an empty line separates sections.

#### Scenario: Empty sections
- **WHEN** no room is open in a buffer and the user has no rooms at all
- **THEN** the Favorites, People, Rooms and Low priority headers are rendered with `(0)` and no Buffers header is rendered

### Requirement: Call icon on room lines
While a room has an active call (see matrix-events "Call member state"), its room line SHALL show ` <call icon>` right after the name and before the relative time, using the `call` icon in the `neoment-room-call` face. Whether the call is active SHALL be judged at the render's time, and rendering SHALL not change the room's call members. This holds in every section, including the Spaces tree. Invited rooms SHALL show no call icon.

#### Scenario: Room with an active call
- **WHEN** the room "dev" has an active call and activity 5 minutes ago
- **THEN** its line shows `dev`, then the call icon in the `neoment-room-call` face, then ` 5m`

#### Scenario: Call ends
- **WHEN** the only call member of "dev" leaves
- **THEN** the line of "dev" no longer shows the call icon after the next render

#### Scenario: Plain call icon
- **WHEN** `neoment-icons` is set to `neoment-plain-icons` and a room has an active call
- **THEN** its line shows `☎` after the name

### Requirement: Open a room's call from the rooms list
In `neoment-rooms-mode`, `Z` SHALL open the call of the room on the current line, as the room buffer's `Z` does (see message-actions). It works on joined and invited room lines. Without a room on the line it SHALL show `No room found on this line. Position the cursor directly over the room name.`.

#### Scenario: Open a call from the list
- **WHEN** the user presses `Z` on the line of `!abc:s`
- **THEN** the browser is asked to open `https://app.element.io/#/room/%21abc%3As`

#### Scenario: No room on the line
- **WHEN** the user presses `Z` on a section header line
- **THEN** `No room found on this line. Position the cursor directly over the room name.` is shown and no browser is opened

### Requirement: Encrypted message preview
When the last message of a room is an encrypted one, its preview SHALL show the decrypted message, open room or not, as for any message. While it is not decrypted, the preview SHALL show `Encrypted message` as the content, in every preview style, instead of an older message or the placeholder text.

#### Scenario: Newest message is encrypted
- **WHEN** a room's last readable message is `hi` and an encrypted message that cannot be decrypted follows it
- **THEN** the preview shows `Encrypted message`

#### Scenario: After a restart
- **WHEN** the session is restored and the room's saved last message is encrypted
- **THEN** the preview shows `Encrypted message`

#### Scenario: Decrypted in an unopened room
- **WHEN** a sync brings the encrypted message `lunch?` for a room that is not open, and the helper decrypts it
- **THEN** the preview changes to `lunch?`

#### Scenario: Edited in an unopened room
- **WHEN** an encrypted edit of that message to `dinner?` arrives and is decrypted
- **THEN** the preview changes to `dinner?`
