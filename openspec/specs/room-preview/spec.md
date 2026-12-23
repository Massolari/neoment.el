# room-preview Specification

## Purpose

Lets the user read the recent timeline of a room they have not joined, without joining it, sending anything to it or storing it, and join it from there when it looks interesting.

## Requirements

### Requirement: Preview command
`neoment-preview-room` SHALL read `Room id or alias: ` and preview that room. It SHALL show `Not logged in` when there is no session, `Enter a room id or alias to preview` for blank input, and `Cannot preview the user <x>; enter a room id or alias` for a user id, sending no request in those cases. The input is trimmed.

#### Scenario: Preview an alias
- **WHEN** the logged-in user runs `neoment-preview-room` and enters `#emacs:matrix.org`
- **THEN** a preview of `#emacs:matrix.org` is requested

#### Scenario: Blank input
- **WHEN** the user enters `  `
- **THEN** `Enter a room id or alias to preview` is shown and no request is sent

#### Scenario: User id
- **WHEN** the user enters `@bob:s`
- **THEN** `Cannot preview the user @bob:s; enter a room id or alias` is shown and no request is sent

### Requirement: Preview of a joined room opens it
Previewing a room the user is a member of SHALL show `Room <x> already joined. Opening...` and open its normal room buffer next to the room list, sending no preview request. `<x>` is the input.

#### Scenario: Joined room
- **WHEN** the user is a member of `!r:s` and previews `!r:s`
- **THEN** the room buffer of `!r:s` opens and no `/messages` request is sent for a preview

### Requirement: Preview of a space opens the space buffer
When the room summary of the previewed room has `room_type` `m.space`, the preview SHALL open the space buffer of that room (its hierarchy) instead of a preview buffer, without joining.

#### Scenario: Space
- **WHEN** the user previews `#club:s` and its summary has `room_type` `m.space`
- **THEN** the space buffer of the space opens and no join request is sent

### Requirement: Alias resolution
An alias SHALL be resolved with `GET /_matrix/client/v3/directory/room/{alias}` before the room is fetched. The `servers` of the answer SHALL be added to the room's `via` servers. When the alias does not exist, `Room <alias> not found` SHALL be shown and no buffer is created.

#### Scenario: Alias resolved
- **WHEN** the user previews `#emacs:matrix.org` and the server answers `room_id` `!e:matrix.org` with `servers` `["matrix.org"]`
- **THEN** the room `!e:matrix.org` is fetched and `matrix.org` is among its `via` servers

#### Scenario: Unknown alias
- **WHEN** the alias lookup answers 404 `M_NOT_FOUND`
- **THEN** `Room #nope:s not found` is shown and no preview buffer exists

### Requirement: Preview requests
The preview SHALL request the room summary (`/_matrix/client/v1/room_summary/{roomId}`, with the `via` servers) and the newest page of the timeline (`GET /_matrix/client/v3/rooms/{roomId}/messages` with `dir=b`, `limit=20`, a filter with `lazy_load_members` true, and no `from`). A failed summary SHALL NOT stop the preview. The whole room state SHALL NOT be requested.

#### Scenario: Requests sent
- **WHEN** the user previews `!r:s` with `via` `other.org`
- **THEN** a room summary request for `!r:s` whose `via` contains `other.org` and a `/messages` request for `!r:s` with `dir=b`, `limit=20` and `lazy_load_members` are sent

#### Scenario: Summary unavailable
- **WHEN** the summary request fails with 404 and `/messages` succeeds
- **THEN** the preview buffer opens with the messages

### Requirement: Preview shows no empty buffer while loading
`Loading preview of <x>...` SHALL be shown in the echo area while the preview loads. The preview buffer SHALL be created only once the first page of messages arrived, so a failed preview never leaves an empty buffer.

#### Scenario: Loading
- **WHEN** the user previews `!r:s` and the `/messages` answer has not arrived
- **THEN** `Loading preview of !r:s...` is shown and no preview buffer exists yet

### Requirement: Rooms that cannot be previewed
When the summary has `world_readable` false, or `/messages` answers 403, `M_FORBIDDEN`, 404 or `M_NOT_FOUND`, no preview buffer SHALL be shown and a question SHALL be asked from the command loop, with the choices Join and Cancel, or Knock and Cancel when the room's `join_rule` is `knock`. When `world_readable` is false, `/messages` SHALL NOT be requested.

#### Scenario: Not world readable
- **WHEN** the summary of `!r:s` has `world_readable` false and `join_rule` `public`
- **THEN** no `/messages` request is sent, no preview buffer exists, and `This room can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Knock room
- **WHEN** the room cannot be previewed and its `join_rule` is `knock`
- **THEN** the choices are Knock and Cancel, and Knock asks `Reason (optional): ` and knocks through the room's `via` servers

#### Scenario: Join from the question
- **WHEN** the user picks Join
- **THEN** a join request through the room's `via` servers is sent and the room opens as a normal room buffer on success

#### Scenario: Cancel
- **WHEN** the user picks Cancel
- **THEN** no request is sent

### Requirement: Wording of the cannot-preview question
The cannot-preview question SHALL say that the homeserver isn't in the room when `/messages` refused a room whose summary has `world_readable` true; otherwise it SHALL be `This room can't be previewed; join it to read messages`.

#### Scenario: Forbidden by the server
- **WHEN** the summary has `world_readable` true and `/messages` answers 403 `M_FORBIDDEN`
- **THEN** no preview buffer exists and `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages` is asked with Join and Cancel

#### Scenario: Not found by the server
- **WHEN** the summary has `world_readable` true and `/messages` answers 404 `M_NOT_FOUND`
- **THEN** no preview buffer exists and `Your homeserver isn't in this room yet, so it can't be previewed; join it to read messages` is asked

#### Scenario: Refused without a world-readable summary
- **WHEN** the summary is unavailable or lacks `world_readable`, and `/messages` answers 403 `M_FORBIDDEN` or 404 `M_NOT_FOUND`
- **THEN** no preview buffer exists and `This room can't be previewed; join it to read messages` is asked

### Requirement: Other preview errors
Any other error of the alias lookup or of `/messages` SHALL show `Failed to preview room <x>: <e>` and create no buffer.

#### Scenario: Network error
- **WHEN** `/messages` fails with a timeout
- **THEN** `Failed to preview room !r:s: <timeout message>` is shown and no preview buffer exists

### Requirement: Preview buffer
The preview SHALL show a buffer named `*neoment-preview: <name>*`, opened next to the room list, whose header line starts with `Preview — not joined`, followed by the room name, its topic on one line when it has one, and `j join, q close`. `<name>` is the summary's name, else its canonical alias, else the room id. Previewing a room whose preview buffer exists SHALL show that buffer and reload it.

#### Scenario: Header line
- **WHEN** the preview of `!r:s` named `Emacs` with topic `All things Emacs` opens
- **THEN** the buffer `*neoment-preview: Emacs*` is shown and its header line is `Preview — not joined · Emacs - All things Emacs · j join, q close`

#### Scenario: Preview again
- **WHEN** the preview buffer of `!r:s` exists and the user previews `!r:s` again
- **THEN** no second preview buffer is created and the existing one is shown and reloaded

### Requirement: Preview timeline rendering
The preview buffer SHALL render the fetched messages as a room buffer renders them: headers, sender names, date separators, formatting, reply quotes, attachments, inline images, reactions and thread bubbles. Sender names SHALL come from the member events returned with the page. Point SHALL start at the newest message. The preview SHALL show no unread marker, no read receipt line, no typing line and no read-only notice.

#### Scenario: Sender names
- **WHEN** the page has a message from `@a:s` and its state has the member event of `@a:s` with `displayname` `Alice`
- **THEN** the message header shows `Alice`

#### Scenario: Point at the newest message
- **WHEN** the preview buffer opens
- **THEN** point is at the end of the buffer, after the newest message

### Requirement: Preview keys
In the preview buffer `n` and `p` SHALL move between messages, `P` load older messages, `R` go to the replied message, `TAB` expand or cut a reply quote, `o`, `O` and `s` open, open with and save the attachment at point, `z` zoom the image at point, `V` show the raw event, `j` join, `g` reload, `q` close, `f` and `F` open the room pickers, `l` toggle the room list and `?` describe the mode. Every action SHALL work from point with the keyboard.

#### Scenario: Open an attachment
- **WHEN** point is on an image message in the preview and the user presses `o`
- **THEN** the image opens as it would in a room buffer

#### Scenario: Unbound send keys
- **WHEN** the user presses `RET`, `r`, `e`, `a`, `d` or `m` in the preview buffer
- **THEN** no compose buffer opens and no request is sent

### Requirement: Nothing is sent to a previewed room
The preview SHALL send no event, reaction, edit, redaction, read receipt, read marker, account data or typing notification for the previewed room: not when it opens, re-renders, is shown or selected in a window, nor when point moves. `RET` on a reaction bubble in a preview SHALL send nothing.

#### Scenario: Selecting the preview window
- **WHEN** the preview buffer is shown and selected, and then re-rendered
- **THEN** no read marker or receipt request is sent

#### Scenario: Reaction bubble
- **WHEN** point is on a reaction bubble in the preview and the user presses `RET`
- **THEN** no reaction or redaction is sent

### Requirement: Room send commands in a preview
Room commands that write to a room (compose, reply, edit, start a thread, react, redact, set the read marker, upload, leave) run by name in a preview buffer SHALL signal the user error `Not in a room buffer`, send no request and open no compose buffer.

#### Scenario: Compose by name
- **WHEN** the user runs `M-x neoment-room-compose` in a preview buffer
- **THEN** the user error `Not in a room buffer` is signalled and no compose buffer opens

#### Scenario: Redact by name
- **WHEN** the user runs `M-x neoment-room-redact` on a message of a preview buffer
- **THEN** the user error `Not in a room buffer` is signalled, no reason is asked and no redaction is sent

### Requirement: Preview history pagination
`P` in the preview SHALL load the previous page of the timeline (20 messages, `dir=b`, from the token the previous page ended with) and re-render keeping point on the same text. When the start of the room was reached, `No more messages to load` SHALL be shown and no request sent.

#### Scenario: Load older messages
- **WHEN** the first page ended with `end` `t1` and the user presses `P`
- **THEN** `/messages` is requested with `from=t1` and `dir=b`, and the older messages appear above the others

#### Scenario: Start of the room
- **WHEN** the previous page had no `end` and the user presses `P`
- **THEN** `No more messages to load` is shown and no request is sent

### Requirement: Preview reload
`g` in the preview SHALL drop the loaded messages and fetch the newest page and the summary again. The preview SHALL NOT update by itself while open.

#### Scenario: Reload
- **WHEN** new messages were sent to the room after the preview opened and the user presses `g`
- **THEN** the preview shows the newest page, including those messages

### Requirement: Join from the preview
`j` in the preview SHALL join as the room directory's `RET` does for a room the user is not a member of (knock offer for `knock`, join then knock offer for `knock_restricted`, else `Do you want to join this room?`), through the `via` servers the preview was opened with plus those of the alias lookup. On success the preview buffer SHALL be killed and the room open as a normal room buffer next to the room list. When the user already joined the room, `j` SHALL open it.

#### Scenario: Join
- **WHEN** the user presses `j` in the preview of `!r:s` opened from the directory of `other.org`, picks Join, and the join succeeds
- **THEN** the join request's `via` contains `other.org`, the preview buffer is killed and the room buffer of `!r:s` opens

#### Scenario: Cancel the join
- **WHEN** the user presses `j` and picks Cancel
- **THEN** no request is sent and the preview stays

#### Scenario: Join fails
- **WHEN** the join fails with 403 `Forbidden` on a `public` room
- **THEN** `Error joining room: Forbidden` is shown and the preview stays

### Requirement: Close the preview
`q` SHALL kill the preview buffer. Killing a preview buffer SHALL drop the previewed room's messages, names and cached reply quotes.

#### Scenario: Close
- **WHEN** the user presses `q` in the preview
- **THEN** the preview buffer no longer exists

### Requirement: Previewed rooms are not stored
A previewed room SHALL NOT be added to the joined rooms, SHALL NOT appear in the rooms list or the room pickers, and SHALL NOT be written to the room cache, before, during or after the preview. Preview messages SHALL NOT produce desktop notifications.

#### Scenario: Rooms list
- **WHEN** the preview of `!r:s` is open
- **THEN** the rooms list does not show `!r:s`, and the saved room cache has no entry for `!r:s`

#### Scenario: After closing
- **WHEN** the preview of `!r:s` is closed
- **THEN** nothing about `!r:s` remains in the client's rooms

### Requirement: Quit kills preview buffers
`neoment-quit` SHALL kill preview buffers like the other Neoment buffers.

#### Scenario: Quit
- **WHEN** a preview buffer is open and the user runs `neoment-quit`
- **THEN** the preview buffer is killed

### Requirement: Previews from server replies are not shown over a busy minibuffer
When a preview buffer would be shown, or the cannot-preview question asked, because a server reply arrived (the first page of messages, an alias lookup, a summary or a refused `/messages`) while the minibuffer is active, the client SHALL NOT show it or ask it: no window switch, no new buffer and no focus change, no prompt and no error. It SHALL show `Preview of <name> not opened: minibuffer is busy; preview it again`, `<name>` naming the room. Otherwise the preview SHALL behave as before.

#### Scenario: First page arrives while the minibuffer is active
- **WHEN** the user previews `!r:s` named `Emacs`, then starts another command that reads from the minibuffer, and the `/messages` reply arrives while that minibuffer is active
- **THEN** `Preview of Emacs not opened: minibuffer is busy; preview it again` is shown, no preview buffer exists, the selected window is unchanged, the previewed room is not kept and no error is signalled

#### Scenario: First page arrives while the minibuffer is inactive
- **WHEN** the `/messages` reply of the preview of `!r:s` named `Emacs` arrives while no minibuffer is active
- **THEN** the buffer `*neoment-preview: Emacs*` is shown next to the room list

#### Scenario: Reload of a hidden preview while the minibuffer is active
- **WHEN** the user presses `g` in the preview of `Emacs`, switches that window to another buffer, starts a command that reads from the minibuffer, and the `/messages` reply arrives while it is active
- **THEN** the preview buffer holds the new page but is not shown in any window, the selected window is unchanged and `Preview of Emacs not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Alias resolves to an existing preview while the minibuffer is active
- **WHEN** the preview buffer of `!r:s` exists, the user previews `#emacs:s`, and the alias lookup answering `!r:s` arrives while the minibuffer is active
- **THEN** the existing preview buffer is neither shown nor reloaded, no `/messages` request is sent and `Preview of #emacs:s not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Cannot-preview question while the minibuffer is active
- **WHEN** the summary of `!r:s` with alias `#r:s` has `world_readable` false, and the minibuffer is active when the question would be asked
- **THEN** no question is asked, no request is sent and `Preview of #r:s not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Refused messages while the minibuffer is active
- **WHEN** `/messages` for the preview of `!r:s` answers 403 `M_FORBIDDEN`, and the minibuffer is active when the question would be asked
- **THEN** no question is asked and `Preview of !r:s not opened: minibuffer is busy; preview it again` is shown

#### Scenario: Cannot-preview question asked directly
- **WHEN** the user presses the preview key on a room that is not world readable in the room directory
- **THEN** the cannot-preview question is asked as before, with no busy-minibuffer check
